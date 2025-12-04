//
//  BLEManager.swift
//  OpenRing-iOS
//
//  完全对齐Android BLEService.java实现：
//  - 11级连接状态机
//  - ECG心电图支持
//  - RSSI信号强度读取
//  - 超时检测和自动重试
//  - 后台模式支持
//  - 混合架构：SDK连接 + 原生数据监听
//

import Foundation
import CoreBluetooth
import Combine
import BCLRingSDK

/// 混合蓝牙管理器（完全对齐Android BLEService）
class BLEManager: NSObject {
    static let shared = BLEManager()

    // MARK: - UUID定义（对齐Android line 52-61）
    private let RBL_SERVICE = CBUUID(string: "BAE80001-4F05-4503-8E65-3AF1F7329D1F")
    private let RBL_DEVICE_RX_UUID = CBUUID(string: "BAE80011-4F05-4503-8E65-3AF1F7329D1F")  // Notify
    private let RBL_DEVICE_TX_UUID = CBUUID(string: "BAE80010-4F05-4503-8E65-3AF1F7329D1F")  // Write

    // ECG服务UUID（对齐Android line 59-61）
    private let RBL_SERVICE_ECG = CBUUID(string: "974cbe40-3e83-465e-acde-6f92fe712134")
    private let RBL_DEVICE_RX_UUID_ECG = CBUUID(string: "974cbe43-3e83-465e-acde-6f92fe712134")
    private let RBL_DEVICE_TX_UUID_ECG = CBUUID(string: "974cbe41-3e83-465e-acde-6f92fe712134")

    // MARK: - Published状态
    @Published var connectedDevice: DeviceInfo?
    @Published var batteryLevel: Int = 0
    @Published var scannedDevices: [BluetoothDevice] = []
    @Published var currentConnectionStatus: ConnectionStatus = .disconnected
    @Published var currentRSSI: Int = 0

    // 缓存扫描到的外设对象（对齐Android保存BluetoothDevice）
    private var cachedPeripherals: [String: CBPeripheral] = [:]  // key: macAddress
    private var peripheralMacMapping: [UUID: String] = [:]  // UUID -> macAddress映射
    private var macToIdentifier: [String: UUID] = [:]
    private var peripheralByIdentifier: [UUID: CBPeripheral] = [:]
    private var pendingConnectionKey: String?
    private var deferredConnectKey: String?
    private var isScanning = false
    private var pendingCoreBluetoothScan = false

    // ✅ 跟踪是否是用户主动断开（修复自动重连问题）
    private var isManualDisconnect = false

    // MARK: - 回调
    var onRawDataReceived: ((Data) -> Void)?
    var onConnectionStatusChanged: ((ConnectionStatus) -> Void)?
    var onVitalSignsReceived: ((VitalSigns) -> Void)?
    var onPPGDataReceived: ((RawBLEDataParser.RealtimeWaveformFrame) -> Void)?
    var onRSSIUpdate: ((Int) -> Void)?

    // MARK: - NotificationHandler集成（对齐Android广播机制）
    private let notificationHandler = NotificationHandler.shared
    private var commandAdapter: BLECommandAdapter?  // 强引用持有适配器，防止被释放

    /// 获取NotificationHandler实例（用于配置回调、图表等）
    func getNotificationHandler() -> NotificationHandler {
        return notificationHandler
    }

    // MARK: - 原生CoreBluetooth
    private var centralManager: CBCentralManager?
    var connectedPeripheral: CBPeripheral?  // internal - 允许MainTabViewModel访问
    private var rxCharacteristic: CBCharacteristic?
    private var txCharacteristic: CBCharacteristic?

    // ECG特征（对齐Android line 94-96）
    private var rxCharacteristicECG: CBCharacteristic?
    private var txCharacteristicECG: CBCharacteristic?
    private var alreadySetupECG = false

    // MARK: - 超时和重试机制（对齐Android）
    private var commandTimeoutTimer: Timer?
    private let commandTimeoutSeconds: TimeInterval = 5.0  // 对齐Android 5秒超时
    private var retryCount = 0
    private let maxRetryCount = 3
    private var commandCompletion: ((Result<Void, Error>) -> Void)?  // 命令回调

    // ✅ 新增：连接超时保护（30秒）
    private var connectionTimeoutTimer: Timer?
    private let connectionTimeoutSeconds: TimeInterval = 30.0

    // MARK: - RSSI定时读取
    private var rssiTimer: Timer?

    // MARK: - Keep-Alive机制（额外保障）
    private var keepAliveTimer: Timer?

    // 🔧 DEBUG：数据接收性能监控
    private var lastDataReceiveTime: Date?
    private var dataReceiveCount = 0
    private var dataReceiveStartTime: Date?

    private override init() {
        super.init()
        setupSDK()
        setupCoreBluetoothForDataMonitoring()
        setupNotificationHandlerCallbacks()
    }

    // MARK: - NotificationHandler回调配置
    private func setupNotificationHandlerCallbacks() {
        // 设置设备命令回调，让NotificationHandler可以发送命令（对齐Android）
        let adapter = BLECommandAdapter(bleManager: self)
        commandAdapter = adapter  // 强引用持有，防止被释放
        notificationHandler.deviceCommandCallback = adapter

        // ✅ 设置电池电量回调，让NotificationHandler可以更新电池电量
        notificationHandler.batteryLevelCallback = self
    }

    /// 命令适配器：将NotificationHandler的命令发送请求转发到BLEManager
    private class BLECommandAdapter: NotificationHandler.DeviceCommandCallback {
        weak var bleManager: BLEManager?

        init(bleManager: BLEManager) {
            self.bleManager = bleManager
        }

        func sendCommand(commandData: Data) {
            // 注释掉命令发送debug日志，避免影响蓝牙连接debug日志的观察
            // print("🔵 BLECommandAdapter.sendCommand called with \(commandData.count) bytes")
            // print("🔵 原始命令: \(commandData.map { String(format: "%02X", $0) }.joined(separator: " "))")

            // 直接使用CoreBluetooth发送命令
            bleManager?.sendCommand(commandData) { result in
                switch result {
                case .success:
                    break  // 成功时不打印日志，避免刷屏
                    // print("✅ 命令发送成功")
                case .failure(let error):
                    // 保留失败日志，因为这可能与蓝牙断开有关
                    print("❌ [BLE] 命令发送失败: \(error.localizedDescription)")
                }
            }
        }

        func onMeasurementStarted() {
        }

        func onMeasurementStopped() {
        }

        func onExerciseStarted(duration: Int, segmentTime: Int) {
        }

        func onExerciseStopped() {
        }
    }

    // MARK: - SDK初始化（用于连接管理和命令发送）
    private func setupSDK() {
        // ✅ 修复：使用SDK进行连接管理，解决90秒超时问题
        // SDK内部会处理Connection Supervision Timeout，自动维持连接活跃
        BCLRingManager.shared.systemBluetoothStateBlock = { [weak self] state in
            print("📶 SDK Bluetooth状态: \(state)")
            guard let self = self else { return }

            // 将SDK状态映射到我们的连接状态
            switch state {
            case .poweredOn:
                if let pendingKey = self.deferredConnectKey {
                    print("🔁 蓝牙已就绪，重新发起待处理连接: \(pendingKey)")
                    self.deferredConnectKey = nil
                    DispatchQueue.main.async {
                        self.performConnect(macAddress: pendingKey)
                    }
                }
            case .poweredOff, .unauthorized, .unsupported:
                self.updateConnectionStatus(.disconnected, updateDeviceInfo: false)
            default:
                break
            }
        }

        // 监听SDK连接状态变化
        BCLRingManager.shared.bluetoothConnectStateBlock = { [weak self] state in
            guard let self = self else { return }
            print("🔗 SDK连接状态: \(state)")

            // ✅ 关键修复：如果是手动断开，阻止SDK自动重连
            if self.isManualDisconnect && state == .connecting {
                print("🚫 [自动重连拦截] 检测到SDK尝试自动重连，但用户已手动断开，停止重连")
                // 立即断开连接以阻止自动重连
                if let peripheral = self.connectedPeripheral {
                    BCLRingManager.shared.disconnect(peripheral: peripheral)
                } else {
                    BCLRingManager.shared.disconnect()
                }
                return
            }

            // 将SDK状态映射到我们的ConnectionStatus
            switch state {
            case .connecting:
                self.updateConnectionStatus(.gattConnecting, updateDeviceInfo: false)
            case .connected:
                self.updateConnectionStatus(.connected, updateDeviceInfo: true)
                // 连接成功后，开始监控RSSI（仅用于信号强度显示）
                self.startRSSITimer()
                // 注意：keep-alive在Notify启用后才启动，这里不启动
            case .disconnected, .disconnecting:
                self.updateConnectionStatus(.disconnected, updateDeviceInfo: true)
                self.stopRSSITimer()
                self.stopKeepAliveTimer()  // ✅ 断开时停止keep-alive
            case .connectionFailed:
                self.updateConnectionStatus(.disconnected, updateDeviceInfo: true)
                self.stopRSSITimer()
                self.stopKeepAliveTimer()  // ✅ 连接失败时停止keep-alive
            @unknown default:
                break
            }
        }

        // 监听电池电量通知
        BCLRingManager.shared.batteryNotifyBlock = { [weak self] battery in
            guard let self = self else { return }
            print("🔋 电池电量: \(battery)%")
            self.batteryLevel = battery
            if var device = self.connectedDevice {
                device.batteryLevel = battery
                self.connectedDevice = device
            }
        }
    }

    // MARK: - 原生CoreBluetooth初始化（支持后台模式）
    private func setupCoreBluetoothForDataMonitoring() {
        // 对齐Android，支持后台蓝牙通信
        // 需要在Info.plist配置 UIBackgroundModes: bluetooth-central
        let options: [String: Any] = [
            CBCentralManagerOptionRestoreIdentifierKey: "com.openring.central",
            CBCentralManagerOptionShowPowerAlertKey: true
        ]
        centralManager = CBCentralManager(delegate: self, queue: nil, options: options)
    }

    // MARK: - 扫描和连接（使用SDK扫描，解决连接管理问题）
    func startScan() {
        print("🔍 开始扫描BCL指环设备（使用SDK）…")
        DispatchQueue.main.async {
            self.scannedDevices = []
        }

        updateConnectionStatus(.scanning, updateDeviceInfo: false)

        // ✅ 使用SDK扫描（SDK会自动管理底层蓝牙）
        BCLRingManager.shared.startScan { [weak self] result in
            guard let self = self else { return }

            switch result {
            case .success(let devices):
                print("📡 SDK扫描到 \(devices.count) 个设备")

                // 将SDK设备模型转换为我们的BluetoothDevice模型
                DispatchQueue.main.async {
                    self.scannedDevices = devices.map { sdkDevice in
                        let deviceName = sdkDevice.localName ?? sdkDevice.peripheralName ?? sdkDevice.peripheral.name ?? "BCL Ring"
                        return BluetoothDevice(
                            name: deviceName,
                            macAddress: sdkDevice.macAddress ?? sdkDevice.peripheral.identifier.uuidString,
                            peripheralUUID: sdkDevice.peripheral.identifier.uuidString,
                            rssi: sdkDevice.rssi?.intValue ?? -100,
                            isConnected: sdkDevice.peripheral.state == .connected
                        )
                    }

                    // 缓存外设对象
                    for sdkDevice in devices {
                        let mac = sdkDevice.macAddress ?? sdkDevice.peripheral.identifier.uuidString
                        self.cachePeripheral(sdkDevice.peripheral, macAddress: mac)

                        // 检查是否有待连接的设备
                        if let pending = self.pendingConnectionKey,
                           let normalizedPending = self.normalizeMacAddress(pending),
                           let normalizedDevice = self.normalizeMacAddress(mac),
                           normalizedPending == normalizedDevice {
                            print("🔁 SDK扫描已发现待连接设备，立即发起连接")
                            self.pendingConnectionKey = nil
                            self.performConnect(macAddress: pending)
                        }
                    }
                }

            case .failure(let error):
                print("❌ SDK扫描失败: \(error)")
                self.updateConnectionStatus(.disconnected, updateDeviceInfo: false)
            }
        }
    }

    func stopScan() {
        // ✅ 使用SDK停止扫描
        BCLRingManager.shared.stopScan()
        print("🛑 已停止SDK扫描")

        if currentConnectionStatus == .scanning {
            updateConnectionStatus(.disconnected, updateDeviceInfo: false)
        }
    }

    // MARK: - 扫描辅助方法
    private func retrieveNativePeripheral(by identifier: UUID) -> CBPeripheral? {
        if let cached = peripheralByIdentifier[identifier] {
            return cached
        }
        guard let central = centralManager else { return nil }
        let peripherals = central.retrievePeripherals(withIdentifiers: [identifier])
        if let found = peripherals.first {
            peripheralByIdentifier[identifier] = found
            return found
        }
        return nil
    }

    private func startCoreBluetoothScanIfPossible() {
        guard let central = centralManager else { return }

        guard central.state == .poweredOn else {
            print("⚠️ CoreBluetooth未就绪，等待state变为PoweredOn…")
            return
        }

        if isScanning {
            return
        }

        let options: [String: Any] = [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        central.scanForPeripherals(withServices: nil, options: options)
        isScanning = true
        pendingCoreBluetoothScan = false
        print("🔎 CoreBluetooth扫描已启动")
    }

    private func ensureNativeScanActive() {
        if !isScanning {
            startCoreBluetoothScanIfPossible()
        }
    }

    private func handleDiscoveredPeripheral(_ peripheral: CBPeripheral,
                                             advertisementData: [String: Any],
                                             rssi: NSNumber) {
        guard shouldIncludePeripheral(peripheral, advertisementData: advertisementData) else { return }

        peripheralByIdentifier[peripheral.identifier] = peripheral
        print("📡 原生扫描到设备: \(peripheral.name ?? "Unknown") RSSI=\(rssi)")

        let deviceKey = resolveDeviceKey(for: peripheral, advertisementData: advertisementData)
        cachePeripheral(peripheral, macAddress: deviceKey)

        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "BCL Ring"
        upsertScannedDevice(name: name,
                            macAddress: deviceKey,
                            peripheral: peripheral,
                            rssi: rssi.intValue)

        if let pending = pendingConnectionKey,
           let normalizedPending = normalizeMacAddress(pending),
           let normalizedDevice = normalizeMacAddress(deviceKey),
           normalizedPending == normalizedDevice {
            print("🔁 原生扫描已发现待连接设备，立即发起连接")
            pendingConnectionKey = nil
            DispatchQueue.main.async {
                self.performConnect(macAddress: pending)
            }
        }
    }

    private func shouldIncludePeripheral(_ peripheral: CBPeripheral,
                                         advertisementData: [String: Any]) -> Bool {
        if peripheralMacMapping[peripheral.identifier] != nil {
            return true
        }

        let localName = ((advertisementData[CBAdvertisementDataLocalNameKey] as? String)
                          ?? peripheral.name
                          ?? "").uppercased()
        return !localName.isEmpty && localName.contains("BCL")
    }

    private func resolveDeviceKey(for peripheral: CBPeripheral,
                                  advertisementData: [String: Any]) -> String {
        if let cached = peripheralMacMapping[peripheral.identifier] {
            return cached
        }

        if let mac = parseMacAddress(from: advertisementData) {
            let normalized = normalizeMacAddress(mac) ?? mac.uppercased()
            peripheralMacMapping[peripheral.identifier] = normalized
            macToIdentifier[normalized] = peripheral.identifier
            return normalized
        }

        let uuidKey = peripheral.identifier.uuidString.uppercased()
        peripheralMacMapping[peripheral.identifier] = uuidKey
        return uuidKey
    }

    private func updateDeviceList(identifier: UUID,
                                  name: String?,
                                  macAddress: String,
                                  rssi: Int?) {
        DispatchQueue.main.async {
            if let index = self.scannedDevices.firstIndex(where: { $0.peripheralUUID.uppercased() == identifier.uuidString.uppercased() }) {
                let existing = self.scannedDevices[index]
                let updated = BluetoothDevice(
                    id: existing.id,
                    name: name ?? existing.name,
                    macAddress: macAddress,
                    peripheralUUID: identifier.uuidString.uppercased(),
                    rssi: rssi ?? existing.rssi,
                    isConnected: existing.isConnected
                )
                self.scannedDevices[index] = updated
            }
        }
    }

    private func upsertScannedDevice(name: String,
                                     macAddress: String,
                                     peripheral: CBPeripheral,
                                     rssi: Int) {
        let normalizedMac = normalizeMacAddress(macAddress) ?? macAddress.uppercased()
        let uuidString = peripheral.identifier.uuidString.uppercased()

        DispatchQueue.main.async {
            if let index = self.scannedDevices.firstIndex(where: { $0.macAddress == normalizedMac }) {
                let existing = self.scannedDevices[index]
                let updated = BluetoothDevice(
                    id: existing.id,
                    name: name,
                    macAddress: normalizedMac,
                    peripheralUUID: uuidString,
                    rssi: rssi,
                    isConnected: peripheral.state == .connected
                )
                self.scannedDevices[index] = updated
                return
            }

            if let index = self.scannedDevices.firstIndex(where: { $0.peripheralUUID.uppercased() == uuidString }) {
                let existing = self.scannedDevices[index]
                let updated = BluetoothDevice(
                    id: existing.id,
                    name: name,
                    macAddress: normalizedMac,
                    peripheralUUID: uuidString,
                    rssi: rssi,
                    isConnected: peripheral.state == .connected
                )
                self.scannedDevices[index] = updated
                return
            }

            let newDevice = BluetoothDevice(
                name: name,
                macAddress: normalizedMac,
                peripheralUUID: uuidString,
                rssi: rssi,
                isConnected: peripheral.state == .connected
            )
            self.scannedDevices.append(newDevice)
        }
    }

    private func parseMacAddress(from advertisementData: [String: Any]) -> String? {
        if let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           let mac = macString(from: manufacturerData) {
            return mac
        }

        if let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
            for data in serviceData.values {
                if let mac = macString(from: data) {
                    return mac
                }
            }
        }

        return nil
    }

    private func macString(from data: Data) -> String? {
        guard data.count >= 6 else { return nil }
        let macBytes = data.suffix(6)
        guard macBytes.contains(where: { $0 != 0x00 && $0 != 0xFF }) else { return nil }
        return macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    private func normalizeMacAddress(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleaned = trimmed.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        guard cleaned.count == 12 else { return nil }

        var segments: [String] = []
        for index in stride(from: 0, to: 12, by: 2) {
            let start = cleaned.index(cleaned.startIndex, offsetBy: index)
            let end = cleaned.index(start, offsetBy: 2)
            segments.append(String(cleaned[start..<end]))
        }
        return segments.joined(separator: ":")
    }

    private func cachePeripheral(_ peripheral: CBPeripheral, macAddress: String) {
        peripheralByIdentifier[peripheral.identifier] = peripheral
        if let normalized = normalizeMacAddress(macAddress) {
            cachedPeripherals[normalized] = peripheral
            macToIdentifier[normalized] = peripheral.identifier
        }
    }

    private func deviceKey(for peripheral: CBPeripheral) -> String {
        return peripheralMacMapping[peripheral.identifier] ?? peripheral.identifier.uuidString.uppercased()
    }

    func connect(macAddress: String, peripheralUUID: String? = nil) {
        retryCount = 0
        performConnect(macAddress: macAddress, preferredUUID: peripheralUUID)
    }

    private func peripheral(forUUIDString uuidString: String) -> CBPeripheral? {
        guard let uuid = UUID(uuidString: uuidString) else { return nil }
        if let existing = peripheralByIdentifier[uuid] {
            return existing
        }
        return retrieveNativePeripheral(by: uuid)
    }

    private func peripheral(for deviceKey: String) -> CBPeripheral? {
        let trimmed = deviceKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if let peripheral = peripheral(forUUIDString: trimmed) {
            return peripheral
        }

        if let normalized = normalizeMacAddress(trimmed) {
            if let peripheral = cachedPeripherals[normalized] {
                return peripheral
            }
            if let identifier = macToIdentifier[normalized],
               let retrieved = retrieveNativePeripheral(by: identifier) {
                cachePeripheral(retrieved, macAddress: normalized)
                return retrieved
            }
            return nil
        }

        if let peripheral = peripheral(forUUIDString: trimmed.uppercased()) {
            return peripheral
        }

        return nil
    }

    // MARK: - 连接实现（使用SDK连接，解决90秒超时问题）
    private func performConnect(macAddress: String, preferredUUID: String? = nil) {
        let normalizedMac = normalizeMacAddress(macAddress) ?? macAddress.uppercased()

        print("📱 [连接] 准备使用SDK连接设备: \(normalizedMac)")

        // 尝试从缓存中获取外设对象
        var preferredPeripheral: CBPeripheral?
        if let preferredUUID = preferredUUID, !preferredUUID.isEmpty {
            preferredPeripheral = peripheral(forUUIDString: preferredUUID)
        }
        let targetPeripheral = preferredPeripheral ?? peripheral(for: normalizedMac)

        // 如果没有缓存的外设，先启动扫描
        guard let peripheral = targetPeripheral else {
            print("⏳ 未找到外设对象，启动SDK扫描等待设备广播…")
            pendingConnectionKey = normalizedMac
            startScan()
            updateConnectionStatus(.gattConnecting,
                                    macAddress: normalizedMac,
                                    deviceName: nil,
                                    updateDeviceInfo: true)
            return
        }

        updateConnectionStatus(.gattConnecting,
                                macAddress: normalizedMac,
                                deviceName: peripheral.name,
                                peripheralUUID: peripheral.identifier,
                                updateDeviceInfo: true)

        // ✅ 核心修复：使用SDK连接，而不是CoreBluetooth的直接连接
        // SDK会自动处理Connection Supervision Timeout，防止90秒断连
        print("🔄 使用SDK连接外设（自动处理keep-alive）...")
        print("   Peripheral UUID: \(peripheral.identifier)")
        print("   Peripheral Name: \(peripheral.name ?? "Unknown")")
        print("   MAC Address: \(normalizedMac)")

        // ✅ SDK连接配置：根据是否手动断开决定是否启用自动重连
        // 如果是用户主动断开后重连，则重新启用自动重连
        isManualDisconnect = false
        print("🔌 [连接] 启用自动重连")

        BCLRingManager.shared.startConnect(
            peripheral: peripheral,
            isAutoReconnect: !isManualDisconnect,  // ✅ 只在非手动断开时自动重连
            autoReconnectTimeLimit: 600,  // 10分钟自动重连时间限制
            autoReconnectMaxAttempts: 999  // 几乎无限重试
        ) { [weak self] result in
            guard let self = self else { return }

            DispatchQueue.main.async {
                switch result {
                case .success(let deviceInfo):
                    let deviceName = deviceInfo.localName ?? deviceInfo.peripheralName ?? deviceInfo.peripheral.name ?? "BCL Ring"
                    print("✅ [连接] SDK连接成功!")
                    print("   设备名称: \(deviceName)")
                    print("   MAC地址: \(deviceInfo.macAddress ?? "N/A")")
                    print("   UUID: \(deviceInfo.peripheral.identifier)")

                    // 保存连接的外设对象
                    self.connectedPeripheral = deviceInfo.peripheral
                    deviceInfo.peripheral.delegate = self

                    // 缓存外设信息
                    self.peripheralMacMapping[peripheral.identifier] = normalizedMac
                    self.macToIdentifier[normalizedMac] = peripheral.identifier

                    // 更新设备信息
                    self.updateConnectedDeviceInfo(
                        macAddress: normalizedMac,
                        name: deviceName,
                        peripheralUUID: deviceInfo.peripheral.identifier,
                        status: .connected
                    )

                    // 发现服务（SDK已经连接，现在需要发现服务和特征）
                    print("🔍 开始发现服务...")
                    deviceInfo.peripheral.discoverServices([self.RBL_SERVICE, self.RBL_SERVICE_ECG])

                    // 重置重试计数
                    self.retryCount = 0

                case .failure(let error):
                    print("❌ [连接] SDK连接失败: \(error)")
                    self.updateConnectionStatus(.disconnected,
                                                macAddress: normalizedMac,
                                                deviceName: peripheral.name,
                                                peripheralUUID: peripheral.identifier,
                                                updateDeviceInfo: true)

                    // 根据错误类型决定是否重试
                    if self.retryCount < self.maxRetryCount {
                        self.retryCount += 1
                        print("🔄 连接失败，尝试重试 (\(self.retryCount)/\(self.maxRetryCount))...")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            self.performConnect(macAddress: normalizedMac, preferredUUID: preferredUUID)
                        }
                    }
                }
            }
        }
    }

    func disconnect() {
        // ✅ 标记为用户主动断开，禁用自动重连
        isManualDisconnect = true
        print("🔌 [用户主动断开] 禁用自动重连")

        stopRSSITimer()
        stopKeepAliveTimer()  // ✅ 停止keep-alive定时器
        stopCommandTimeout()

        // ✅ 使用SDK断开连接
        if let peripheral = connectedPeripheral {
            print("🔌 断开连接: \(peripheral.name ?? "Unknown")")
            BCLRingManager.shared.disconnect(peripheral: peripheral)
        } else {
            BCLRingManager.shared.disconnect()
        }

        // 清理连接状态
        connectedPeripheral?.delegate = nil
        connectedPeripheral = nil
        rxCharacteristic = nil
        txCharacteristic = nil
        rxCharacteristicECG = nil
        txCharacteristicECG = nil
        alreadySetupECG = false

        updateConnectionStatus(.disconnected)
    }

    // 对齐Android refreshDeviceCache（line 572-589）
    // 注意：iOS的CoreBluetooth没有公开的cache清除API
    // 此方法仅作为接口对齐，实际上iOS系统会自动管理缓存
    private func refreshDeviceCache() {
        // iOS没有等效的gatt.refresh()方法
        // 如需清除缓存，需要用户在系统设置中"忽略此设备"
    }

    // MARK: - 连接状态更新（对齐Android sendStatusChange）
    private func updateConnectionStatus(_ status: ConnectionStatus,
                                        macAddress: String? = nil,
                                        deviceName: String? = nil,
                                        peripheralUUID: UUID? = nil,
                                        updateDeviceInfo: Bool = true) {
        DispatchQueue.main.async {
            self.currentConnectionStatus = status

            if updateDeviceInfo {
                let key = macAddress ?? self.resolveCurrentDeviceKey()
                if let key = key {
                    self.updateConnectedDeviceInfo(macAddress: key,
                                                   name: deviceName,
                                                   peripheralUUID: peripheralUUID,
                                                   status: status)
                }
            }

            self.onConnectionStatusChanged?(status)
        }
    }

    private func resolveCurrentDeviceKey() -> String? {
        if let peripheral = connectedPeripheral {
            return peripheralMacMapping[peripheral.identifier] ?? peripheral.identifier.uuidString.uppercased()
        }
        return connectedDevice?.macAddress
    }

    private func updateConnectedDeviceInfo(macAddress: String,
                                           name: String? = nil,
                                           peripheralUUID: UUID? = nil,
                                           status: ConnectionStatus? = nil,
                                           battery: Int? = nil) {
        let normalized = normalizeMacAddress(macAddress) ?? macAddress.uppercased()
        var device = connectedDevice ?? DeviceInfo(
            ringId: name ?? "BCL Ring",
            macAddress: normalized,
            peripheralUUID: peripheralUUID?.uuidString,
            version: "Unknown",
            batteryLevel: 0,
            connectionStatus: status ?? .disconnected
        )

        device.macAddress = normalized
        if let name = name, !name.isEmpty {
            device.ringId = name
        }
        if let uuid = peripheralUUID {
            device.peripheralUUID = uuid.uuidString
            UserDefaults.standard.set(uuid.uuidString, forKey: "peripheral_uuid")
        }
        if let status = status {
            device.connectionStatus = status
        }
        if let battery = battery {
            device.batteryLevel = battery
        }

        connectedDevice = device
    }

    // MARK: - 特征订阅（对齐Android enableNotification）
    private func subscribeToCharacteristics(service: CBService) {
        guard let peripheral = connectedPeripheral else { return }

        // 发现特征
        if service.uuid == RBL_SERVICE {
            peripheral.discoverCharacteristics([RBL_DEVICE_RX_UUID, RBL_DEVICE_TX_UUID], for: service)
        } else if service.uuid == RBL_SERVICE_ECG {
            peripheral.discoverCharacteristics([RBL_DEVICE_RX_UUID_ECG, RBL_DEVICE_TX_UUID_ECG], for: service)
        }
    }

    private func enableNotifications(for characteristic: CBCharacteristic, isECG: Bool) {
        guard let peripheral = connectedPeripheral else { return }

        print("🔔 准备启用通知 - UUID: \(characteristic.uuid), isECG: \(isECG)")
        print("   特征属性: notify=\(characteristic.properties.contains(.notify)), indicate=\(characteristic.properties.contains(.indicate))")

        peripheral.setNotifyValue(true, for: characteristic)

        if isECG {
            alreadySetupECG = true
        } else {
        }
    }

    // ✅ 新增：连接超时保护
    private func startConnectionTimeoutTimer(for peripheral: CBPeripheral) {
        stopConnectionTimeoutTimer()

        connectionTimeoutTimer = Timer.scheduledTimer(withTimeInterval: connectionTimeoutSeconds, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            print("⏱️ 连接超时（\(self.connectionTimeoutSeconds)秒），取消连接")
            self.centralManager?.cancelPeripheralConnection(peripheral)

            // 如果还有重试次数，自动重试
            if self.retryCount < self.maxRetryCount {
                self.retryCount += 1
                print("🔄 超时后重试连接 (\(self.retryCount)/\(self.maxRetryCount))...")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    guard let self = self, let mac = self.peripheralMacMapping[peripheral.identifier] else { return }
                    self.performConnect(macAddress: mac)
                }
            }
        }
    }

    private func stopConnectionTimeoutTimer() {
        connectionTimeoutTimer?.invalidate()
        connectionTimeoutTimer = nil
    }

    // MARK: - RSSI信号强度读取（仅用于信号监控，不用于保活）
    private func startRSSITimer() {
        stopRSSITimer()

        // 🔧 修复：RSSI读取改为辅助功能（监控信号强度）
        // 实验证明readRSSI()不足以防止90秒超时
        // 降低频率到每10秒，仅用于信号监控和UI显示
        let interval: TimeInterval = 10.0

        rssiTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }

            // 检查连接状态
            guard self.connectedPeripheral != nil else {
                timer.invalidate()
                return
            }

            self.readRSSI()
        }

        // 确保Timer在所有RunLoop模式下都执行
        if let timer = rssiTimer {
            RunLoop.main.add(timer, forMode: .common)
        }

        print("📡 [RSSI] RSSI monitoring started: 每\(interval)秒读取一次（用于信号监控）")
    }

    private func stopRSSITimer() {
        rssiTimer?.invalidate()
        rssiTimer = nil
    }

    func readRSSI() {
        guard let peripheral = connectedPeripheral else {
            stopRSSITimer()
            return
        }

        // 检查外设连接状态
        guard peripheral.state == .connected else {
            stopRSSITimer()
            return
        }

        // 静默执行，仅在回调中打印异常情况
        peripheral.readRSSI()
    }

    // MARK: - Keep-Alive机制（使用Write With Response实现真正的双向通信）
    // ⚠️ 重要发现：SDK的auto-reconnect只是"断开后重连"，不能防止Connection Supervision Timeout
    // 即使有持续的数据流（设备→App），仍然会在90秒断开，因为缺少App→设备的双向通信
    // 解决方案：使用Write With Response定期发送命令，强制进行双向握手
    private func startKeepAliveTimer() {
        stopKeepAliveTimer()

        // 🔧 关键修复：改为30秒间隔（Connection Supervision Timeout约80-90秒）
        // 测试发现：60秒间隔不够，因为keep-alive重置超时后，新的超时窗口在下次keep-alive前就到期了
        // 30秒间隔确保：每个超时窗口内至少有2-3次keep-alive，提供足够冗余
        let interval: TimeInterval = 30.0

        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }

            guard self.connectedPeripheral != nil, self.txCharacteristic != nil else {
                print("⚠️ [KEEP-ALIVE] No connected device, stopping timer")
                timer.invalidate()
                return
            }

            self.sendKeepAliveWithResponse()
        }

        if let timer = keepAliveTimer {
            RunLoop.main.add(timer, forMode: .common)
        }

        print("💓 [KEEP-ALIVE] Started with Write-With-Response: 每\(interval)秒")
        print("   [KEEP-ALIVE] 使用双向通信防止Connection Supervision Timeout（约80-90秒）")
        print("   [KEEP-ALIVE] 30秒间隔确保每个超时窗口内有多次keep-alive，提供冗余")
    }

    private func stopKeepAliveTimer() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
    }

    private func sendKeepAliveWithResponse() {
        guard let peripheral = connectedPeripheral,
              let txCharacteristic = self.txCharacteristic else {
            print("⚠️ [KEEP-ALIVE] Cannot send: no peripheral or characteristic")
            stopKeepAliveTimer()
            return
        }

        let timestamp = Date().timeIntervalSince1970
        print("💓 [KEEP-ALIVE] Sending battery query (Write With Response) at \(String(format: "%.1f", timestamp))")

        // 🔧 关键修复：使用Write With Response而不是Write Without Response
        // 这会触发设备的ACK响应，形成双向Link Layer通信，重置Connection Supervision Timeout
        let batteryCommand = RawBLEDataParser.buildReadBatteryCommand()
        peripheral.writeValue(batteryCommand, for: txCharacteristic, type: .withResponse)

        print("   [KEEP-ALIVE] Write type: withResponse (等待ACK)")
    }

    // MARK: - 测量控制（完全对齐Android LmAPI，使用原始命令）
    func startPPGMeasurement(duration: Int, completion: @escaping (Result<Void, Error>) -> Void) {
        // 使用原始命令发送（对齐Android LmAPI.CUSTOMIZE_CMD）
        let command = RawBLEDataParser.buildStartMeasurementCommand(duration: duration)
        sendCommand(command, completion: completion)
    }

    func stopPPGMeasurement() {
        // 使用原始命令发送
        let command = RawBLEDataParser.buildStopMeasurementCommand()
        sendCommand(command) { _ in }
    }

    // MARK: - 原生命令发送（完全对齐Android BLEService.java:487-516）
    // 使用CoreBluetooth直接发送命令，不依赖SDK
    fileprivate func sendCommand(_ command: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let peripheral = connectedPeripheral,
              let txCharacteristic = self.txCharacteristic else {
            completion(.failure(NSError(domain: "BLE", code: -1, userInfo: [NSLocalizedDescriptionKey: "Device not connected or characteristic not found"])))
            return
        }

        // 发送命令（对齐Android line 491-494: setWriteType(1) = WRITE_TYPE_NO_RESPONSE）
        peripheral.writeValue(command, for: txCharacteristic, type: .withoutResponse)

        // 注释掉命令发送日志，避免影响蓝牙连接debug日志的观察
        // print("📤 发送命令: \(command.map { String(format: "%02X", $0) }.joined(separator: " "))")

        // withoutResponse类型不会触发didWriteValueFor，直接返回成功
        completion(.success(()))
    }

    /// 对外暴露的自定义命令发送接口
    func sendCustomCommand(_ command: Data, completion: ((Result<Void, Error>) -> Void)? = nil) {
        sendCommand(command) { result in
            completion?(result)
        }
    }

    // 用于ECG命令（对齐Android line 503-514: setWriteType(1) = WRITE_TYPE_NO_RESPONSE）
    private func sendECGCommand(_ command: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let peripheral = connectedPeripheral,
              let txCharacteristicECG = self.txCharacteristicECG else {
            completion(.failure(NSError(domain: "BLE", code: -1, userInfo: [NSLocalizedDescriptionKey: "ECG characteristic not found"])))
            return
        }

        peripheral.writeValue(command, for: txCharacteristicECG, type: .withoutResponse)
        // 注释掉ECG命令发送日志，避免影响蓝牙连接debug日志的观察
        // print("📤 发送ECG命令: \(command.map { String(format: "%02X", $0) }.joined(separator: " "))")

        // withoutResponse类型不会触发didWriteValueFor，直接返回成功
        completion(.success(()))
    }

    private func startCommandTimeout(command: Data) {
        stopCommandTimeout()

        commandTimeoutTimer = Timer.scheduledTimer(withTimeInterval: commandTimeoutSeconds, repeats: false) { [weak self] _ in
            self?.onCommandTimeout(command: command)
        }
    }

    private func stopCommandTimeout() {
        commandTimeoutTimer?.invalidate()
        commandTimeoutTimer = nil
    }

    private func onCommandTimeout(command: Data) {
        // 对齐Android: 发送超时通知
    }

    // MARK: - 设备控制
    func syncTime(completion: @escaping (Result<Void, Error>) -> Void) {
        // 使用原始命令发送（对齐Android）
        let command = RawBLEDataParser.buildSyncTimeCommand()
        sendCommand(command, completion: completion)
    }

    func calibrate(completion: @escaping (Result<Void, Error>) -> Void) {
        let command = RawBLEDataParser.buildCalibrateCommand()
        sendCommand(command, completion: completion)
    }

    func readBattery(completion: @escaping (Result<Int, Error>) -> Void) {
        // 使用原始命令发送（对齐Android）
        let command = RawBLEDataParser.buildReadBatteryCommand()
        sendCommand(command) { result in
            switch result {
            case .success:
                // 电池数据会通过通知回调返回
                completion(.success(0))  // 实际值通过回调更新
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    // MARK: - 运动测试（完全对齐Android LmAPI，使用原始命令）
    func startExercise(totalDuration: Int, segmentDuration: Int, completion: @escaping (Result<Void, Error>) -> Void) {
        // 使用原始命令发送（对齐Android LmAPI.CUSTOMIZE_CMD）
        let command = RawBLEDataParser.buildStartExerciseCommand(totalDuration: totalDuration, segmentDuration: segmentDuration)
        sendCommand(command, completion: completion)
    }

    func stopExercise(completion: @escaping (Result<Void, Error>) -> Void) {
        // 使用原始命令发送
        let command = RawBLEDataParser.buildStopExerciseCommand()
        sendCommand(command, completion: completion)
    }
}

// MARK: - CBCentralManagerDelegate
// ✅ 修复说明：SDK接管连接管理后，这些方法主要用于状态监控和后台恢复
// 连接/断开的实际处理由SDK通过bluetoothConnectStateBlock回调
extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        print("📶 CoreBluetooth状态: \(central.state.rawValue)")
        // SDK会通过systemBluetoothStateBlock处理蓝牙状态变化
        // 这里保留用于调试和日志记录
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String : Any],
                        rssi RSSI: NSNumber) {
        // SDK扫描时此方法不会被调用（SDK内部处理）
        // 保留用于调试
        print("📡 [DEBUG] CoreBluetooth发现设备: \(peripheral.name ?? "Unknown")")
    }

    // ⚠️ 注意：以下连接/断开回调现在由SDK处理
    // SDK会触发bluetoothConnectStateBlock回调，我们在setupSDK()中监听
    // 这些方法保留用于后台恢复和调试

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        print("✅ [CoreBluetooth] 连接成功回调 (SDK已处理)")
        // SDK已在startConnect的回调中处理了连接成功
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("❌ [CoreBluetooth] 连接失败回调: \(error?.localizedDescription ?? "Unknown")")
        // SDK已在startConnect的回调中处理了连接失败
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        print("🔌 [CoreBluetooth] 断开连接回调")
        if let error = error {
            print("   原因: \(error.localizedDescription)")
            print("   错误代码: \((error as NSError).code)")
        }
        // SDK已通过bluetoothConnectStateBlock处理断开事件
        // SDK的auto-reconnect会自动处理重连
    }

    // 支持后台恢复（对齐Android Service后台运行）
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String : Any]) {
        if let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
            print("🔄 后台恢复: 发现 \(peripherals.count) 个外设")
            for peripheral in peripherals {
                peripheral.delegate = self
                // 尝试通过SDK重新连接
                if let mac = peripheralMacMapping[peripheral.identifier] {
                    print("   恢复设备: \(peripheral.name ?? "Unknown") (\(mac))")
                    performConnect(macAddress: mac)
                }
            }
        }
    }
}

// MARK: - CBPeripheralDelegate
extension BLEManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else {
            print("❌ 发现服务失败: \(error!.localizedDescription)")
            updateConnectionStatus(.serviceDisconnected,
                                    macAddress: deviceKey(for: peripheral),
                                    deviceName: peripheral.name,
                                    peripheralUUID: peripheral.identifier,
                                    updateDeviceInfo: true)
            return
        }

        print("✅ [状态4] CoreBluetooth发现了 \(services.count) 个服务")
        updateConnectionStatus(.serviceConnected,
                                macAddress: deviceKey(for: peripheral),
                                deviceName: peripheral.name,
                                peripheralUUID: peripheral.identifier,
                                updateDeviceInfo: true)

        for service in services {
            print("  服务UUID: \(service.uuid)")
            if service.uuid == RBL_SERVICE || service.uuid == RBL_SERVICE_ECG {
                print("  ✓ 匹配到目标服务，开始发现特征...")
                subscribeToCharacteristics(service: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else {
            print("❌ 发现特征失败")
            if service.uuid == RBL_SERVICE {
                updateConnectionStatus(.writeDisconnected,
                                        macAddress: deviceKey(for: peripheral),
                                        deviceName: peripheral.name,
                                        peripheralUUID: peripheral.identifier,
                                        updateDeviceInfo: true)
            }
            return
        }

        print("✅ 服务 \(service.uuid) 发现了 \(characteristics.count) 个特征")
        for char in characteristics {
            print("  特征UUID: \(char.uuid), 属性: notify=\(char.properties.contains(.notify)), write=\(char.properties.contains(.write))")
            // PPG服务（对齐Android line 220-235）
            if char.uuid == RBL_DEVICE_TX_UUID {
                txCharacteristic = char
                print("📝 [状态5] 设置Write特征...")
                updateConnectionStatus(.writeConnecting,
                                        macAddress: deviceKey(for: peripheral),
                                        deviceName: peripheral.name,
                                        peripheralUUID: peripheral.identifier,
                                        updateDeviceInfo: true)
            } else if char.uuid == RBL_DEVICE_RX_UUID {
                rxCharacteristic = char
                print("🔔 [状态6] 设置Notify特征，启用通知...")
                updateConnectionStatus(.respondConnecting,
                                        macAddress: deviceKey(for: peripheral),
                                        deviceName: peripheral.name,
                                        peripheralUUID: peripheral.identifier,
                                        updateDeviceInfo: true)
                // 启用PPG通知（对齐Android line 259）
                enableNotifications(for: char, isECG: false)
            }

            // ECG服务（对齐Android line 221-223, 236-238）
            else if char.uuid == RBL_DEVICE_TX_UUID_ECG {
                txCharacteristicECG = char
            } else if char.uuid == RBL_DEVICE_RX_UUID_ECG {
                rxCharacteristicECG = char
                // 不在这里启用，等PPG通知设置完成后再启用（对齐Android line 274-275）
            }
        }
    }

    // 命令写入完成回调（对齐Android onCharacteristicWrite）
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // 停止超时计时器
        stopCommandTimeout()

        if let error = error {
            print("❌ 命令发送失败: \(error.localizedDescription)")
            // 检查是否是keep-alive命令
            if characteristic.uuid == RBL_DEVICE_TX_UUID {
                print("   [KEEP-ALIVE] Write With Response failed - connection may be unstable")
            }
            commandCompletion?(.failure(error))
            commandCompletion = nil
        } else {
            // 检查是否是keep-alive命令
            if characteristic.uuid == RBL_DEVICE_TX_UUID {
                let timestamp = Date().timeIntervalSince1970
                print("✅ [KEEP-ALIVE] Write With Response succeeded at \(String(format: "%.1f", timestamp))")
                print("   [KEEP-ALIVE] 双向通信完成，Connection Supervision Timeout已重置")
            }
            commandCompletion?(.success(()))
            commandCompletion = nil
        }
    }

    // 对齐Android onDescriptorWrite（line 272-278）
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor descriptor: CBDescriptor, error: Error?) {
        guard error == nil else {
            return
        }


        // 对齐Android line 274-276：PPG通知设置完成后，启用ECG通知
        if rxCharacteristicECG != nil && !alreadySetupECG {
            enableNotifications(for: rxCharacteristicECG!, isECG: true)
        }

        // 注意：iOS的CoreBluetooth会自动协商MTU（最大512字节），无需手动请求
        // Android的gatt.requestMtu(512)在iOS中不需要等效实现
    }

    /// 接收原始数据（完全对齐Android line 285-289）
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let receiveTime = Date()

        // 🔧 DEBUG：监控数据接收频率和性能（仅用于统计，不打印日志避免刷屏）
        if dataReceiveStartTime == nil {
            dataReceiveStartTime = receiveTime
        }
        dataReceiveCount += 1
        lastDataReceiveTime = receiveTime

        // 注释掉数据接收相关日志，避免影响蓝牙连接debug日志的观察
        /*
        // 监控数据接收间隔
        if let lastTime = lastDataReceiveTime {
            let interval = receiveTime.timeIntervalSince(lastTime)
            if interval > 0.1 {  // 超过100ms报警
                print("⚠️ [BLE] Data receive gap: \(String(format: "%.3f", interval))s (count: \(dataReceiveCount))")
            }
        }
        lastDataReceiveTime = receiveTime

        // 每100个包打印统计信息
        if dataReceiveCount % 100 == 0 {
            let elapsed = receiveTime.timeIntervalSince(dataReceiveStartTime ?? receiveTime)
            let avgRate = elapsed > 0 ? Double(dataReceiveCount) / elapsed : 0
            print("📊 [BLE] Received \(dataReceiveCount) packets in \(String(format: "%.1f", elapsed))s, rate: \(String(format: "%.1f", avgRate)) pkt/s")
            print("📊 [BLE] Current thread: \(Thread.current.isMainThread ? "MAIN ⚠️" : "BACKGROUND ✅")")
        }
        */

        guard error == nil, let data = characteristic.value else {
            if let error = error {
                print("❌ [BLE] Data receive error: \(error.localizedDescription)")
            } else {
                print("⚠️ [BLE] Data is nil")
            }
            return
        }

        // 🔧 DEBUG：注释掉非数据包打印，避免影响蓝牙连接debug日志的观察
        let isRealtimeData = data.count >= 4 && data[2] == 0x3C && data[3] == 0x02
        /*
        if !isRealtimeData {
            print("📥 [BLE] Non-data packet: \(data.count) bytes")
            print("   HEX: \(data.prefix(20).map { String(format: "%02X", $0) }.joined(separator: " "))")
        }
        */

        // 停止超时定时器（对齐Android line 286）
        stopCommandTimeout()

        // 1. 原始数据回调（保留向后兼容）
        onRawDataReceived?(data)

        // 2. 传递给NotificationHandler统一处理（对齐Android广播机制）
        // Android: sendResultData(data) -> LocalBroadcast -> NotificationHandler.handleNotification
        // iOS: 直接调用NotificationHandler.handleNotification
        notificationHandler.handleNotification(data: data)

        // 3. PPG波形数据回调（仅当是实时波形数据时才解析）
        // 检查是否为实时波形数据: cmd=0x3C, subcmd=0x02
        if isRealtimeData {
            if let frame = RawBLEDataParser.parseRealtimeWaveformData(data) {
                onPPGDataReceived?(frame)
            }
        }
    }

    // 对齐Android onDescriptorWrite的后续流程
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        print("📢 通知状态更新回调 - UUID: \(characteristic.uuid), isNotifying: \(characteristic.isNotifying), error: \(String(describing: error))")

        if let error = error {
            print("❌ 通知启用失败: \(error.localizedDescription)")
            updateConnectionStatus(.respondDisconnected,
                                    macAddress: deviceKey(for: peripheral),
                                    deviceName: peripheral.name,
                                    peripheralUUID: peripheral.identifier,
                                    updateDeviceInfo: true)
            return
        }


        // 检查PPG通知是否成功启用（对齐Android连接成功逻辑）
        if characteristic.uuid == RBL_DEVICE_RX_UUID && characteristic.isNotifying {
            // PPG通知启用成功，连接完全建立（对齐Android状态7）
            print("🎉 [状态7] 连接完全建立！设备已准备好接收命令")
            print("✅ PPG Notify已启用，可以接收设备数据")
            updateConnectionStatus(.connected,
                                    macAddress: deviceKey(for: peripheral),
                                    deviceName: peripheral.name,
                                    peripheralUUID: peripheral.identifier,
                                    updateDeviceInfo: true)
            startRSSITimer()  // 仅用于信号强度监控
            startKeepAliveTimer()  // ✅ 启动真正的keep-alive机制（Write With Response）

            // ✅ 连接成功后立即获取电池电量
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.readBattery { result in
                    switch result {
                    case .success:
                        print("🔋 [初始化] 电池电量查询命令已发送")
                    case .failure(let error):
                        print("⚠️ [初始化] 电池电量查询失败: \(error.localizedDescription)")
                    }
                }
            }
        }

        // ECG通知启用
        if characteristic.uuid == RBL_DEVICE_RX_UUID_ECG && characteristic.isNotifying {
            print("✅ ECG Notify已启用")
        }
    }

    // RSSI读取回调（对齐Android line 291-295）
    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        if let error = error {
            print("⚠️ [RSSI] Read failed: \(error.localizedDescription)")
            return
        }

        let rssiValue = RSSI.intValue
        let oldRSSI = currentRSSI
        currentRSSI = rssiValue

        // 仅在信号异常时打印
        if rssiValue < -80 {
            print("⚠️ [RSSI] Signal weak: \(rssiValue) dBm")
        } else if abs(rssiValue - oldRSSI) > 15 {
            print("📡 [RSSI] Signal changed: \(oldRSSI) → \(rssiValue) dBm")
        }

        onRSSIUpdate?(rssiValue)
    }
}

// MARK: - NotificationHandler.BatteryLevelCallback
extension BLEManager: NotificationHandler.BatteryLevelCallback {
    /// 电池电量回调处理 - 当NotificationHandler收到0x12命令时调用
    func onBatteryLevelReceived(level: Int) {
        print("🔋 [BLE] Battery level updated: \(level)%")

        // 更新 Published 属性，触发 UI 刷新
        self.batteryLevel = level

        // 同步更新 connectedDevice 中的电池电量
        if var device = self.connectedDevice {
            device.batteryLevel = level
            self.connectedDevice = device
        }
    }
}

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
        commandAdapter = adapter  // 强引用持有，防止被���放
        notificationHandler.deviceCommandCallback = adapter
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

    // MARK: - SDK初始化（仅用于命令发送，不用于连接）
    private func setupSDK() {
        // SDK仅用于发送命令（对齐Android LmAPI.CUSTOMIZE_CMD）
        // 连接使用原生CoreBluetooth（对齐Android BluetoothGatt）
        BCLRingManager.shared.systemBluetoothStateBlock = { state in
            print("📶 SDK Bluetooth状态: \(state)")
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

    // MARK: - 扫描和连接（完全对齐Android原生扫描）
    func startScan() {
        print("🔍 开始扫描BCL指环设备…")
        DispatchQueue.main.async {
            self.scannedDevices = []
        }

        // 重置扫描状态但保留已缓存的外设，便于快速重连
        isScanning = false
        pendingCoreBluetoothScan = true

        // 确保上一次扫描已经停止
        centralManager?.stopScan()

        updateConnectionStatus(.scanning, updateDeviceInfo: false)

        // 启动原生CoreBluetooth扫描
        startCoreBluetoothScanIfPossible()
    }

    func stopScan() {
        if pendingConnectionKey == nil {
            centralManager?.stopScan()
            isScanning = false
            pendingCoreBluetoothScan = false
        }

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

    // MARK: - 连接实现（完全对齐Android connectGatt - line 419）
    private func performConnect(macAddress: String, preferredUUID: String? = nil) {
        let normalizedMac = normalizeMacAddress(macAddress) ?? macAddress.uppercased()
        guard let central = centralManager else {
            print("⚠️ CoreBluetooth尚未初始化，延迟连接请求")
            deferredConnectKey = normalizedMac
            return
        }

        guard central.state == .poweredOn else {
            print("⚠️ CoreBluetooth状态为 \(central.state.rawValue)，等待PoweredOn后再连接")
            deferredConnectKey = normalizedMac
            ensureNativeScanActive()
            return
        }

        deferredConnectKey = nil
        var preferredPeripheral: CBPeripheral?
        if let preferredUUID = preferredUUID, !preferredUUID.isEmpty {
            preferredPeripheral = peripheral(forUUIDString: preferredUUID)
        }
        let peripheral = preferredPeripheral ?? peripheral(for: normalizedMac)
        let targetKey = peripheral.map { deviceKey(for: $0) } ?? normalizedMac
        print("📱 [状态1] GATT连接中... 目标: \(targetKey)")

        // 获取缓存的外设对象（对齐Android GlobalParameterUtils.getDevice()）
        guard let peripheral else {
            print("⏳ 未找到原生外设，启动扫描等待设备广播…")
            pendingConnectionKey = targetKey
            ensureNativeScanActive()
            updateConnectionStatus(.gattConnecting,
                                    macAddress: targetKey,
                                    deviceName: nil,
                                    updateDeviceInfo: true)
            return
        }

        updateConnectionStatus(.gattConnecting,
                                macAddress: targetKey,
                                deviceName: peripheral.name,
                                peripheralUUID: peripheral.identifier,
                                updateDeviceInfo: true)

        peripheralMacMapping[peripheral.identifier] = targetKey
        macToIdentifier[targetKey] = peripheral.identifier
        cachePeripheral(peripheral, macAddress: targetKey)

        // 清理旧连接（对齐Android line 411-415）
        if let oldPeripheral = connectedPeripheral, oldPeripheral.identifier != peripheral.identifier {
            print("🧹 清理旧连接...")
            centralManager?.cancelPeripheralConnection(oldPeripheral)
            connectedPeripheral = nil
        }

        // 设置30秒连接超时检测
        DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) { [weak self] in
            guard let self = self else { return }
            if self.currentConnectionStatus == .gattConnecting || self.currentConnectionStatus == .gattConnected {
                print("⏰ 连接超时（30秒）")
                self.centralManager?.cancelPeripheralConnection(peripheral)
                self.updateConnectionStatus(.disconnected,
                                            macAddress: self.deviceKey(for: peripheral),
                                            deviceName: peripheral.name,
                                            peripheralUUID: peripheral.identifier,
                                            updateDeviceInfo: true)
            }
        }

        print("🔄 使用原生CoreBluetooth连接外设...")
        print("   Peripheral UUID: \(peripheral.identifier)")
        print("   Peripheral Name: \(peripheral.name ?? "Unknown")")

        // 原生连接（完全对齐Android line 419: mBluetoothDevice.connectGatt()）
        connectedPeripheral = peripheral
        peripheral.delegate = self
        var connectOptions: [String: Any] = [
            CBConnectPeripheralOptionNotifyOnConnectionKey: true,
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
        ]
        if #available(iOS 13.0, *) {
            connectOptions[CBConnectPeripheralOptionEnableTransportBridgingKey] = true
        }

        // ✅ 启动连接超时保护
        startConnectionTimeoutTimer(for: peripheral)

        centralManager?.connect(peripheral, options: connectOptions)
    }

    func disconnect() {
        stopRSSITimer()
        stopKeepAliveTimer()
        stopCommandTimeout()

        // 原生断开（对齐Android line 186: mBluetoothGatt.disconnect()）
        if let peripheral = connectedPeripheral {
            print("🔌 断开连接: \(peripheral.name ?? "Unknown")")
            centralManager?.cancelPeripheralConnection(peripheral)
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

    // MARK: - Keep-Alive机制（核心保活，防止Connection Supervision Timeout）
    private func startKeepAliveTimer() {
        stopKeepAliveTimer()

        // 🔧 紧急修复：readRSSI()不足以防止90秒超时！
        // 实验证明：即使RSSI读取成功，连接仍在91秒断开
        // 新策略：使用Write操作作为主要保活机制
        // 1. BLE Connection Supervision Timeout = 90秒
        // 2. Write操作保证触发Link Layer数据包交换
        // 3. 每8秒发送一次电池查询（90秒÷8秒=11次，足够冗余）
        // 4. 即使部分Write失败，也有足够的重试机会
        let interval: TimeInterval = 8.0

        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }

            // 检查连接状态
            guard self.connectedPeripheral != nil, self.txCharacteristic != nil else {
                print("⚠️ [KEEP-ALIVE] No connected device, stopping keep-alive timer")
                timer.invalidate()
                return
            }

            self.sendKeepAliveCommand()
        }

        // 🔧 关键：确保Timer在所有RunLoop模式下都执行
        if let timer = keepAliveTimer {
            RunLoop.main.add(timer, forMode: .common)
        }

        print("🔧 [KEEP-ALIVE] Write-based keep-alive started: 每\(interval)秒发送电池查询")
        print("   [KEEP-ALIVE] Expected: ~11 writes in 90 seconds (should prevent timeout)")
        print("   [KEEP-ALIVE] Write operations trigger Link Layer packet exchange")
    }

    private func stopKeepAliveTimer() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
    }

    private func sendKeepAliveCommand() {
        guard connectedPeripheral != nil, txCharacteristic != nil else {
            print("⚠️ [KEEP-ALIVE] Cannot send keep-alive: no peripheral or TX characteristic")
            stopKeepAliveTimer()
            return
        }

        let timestamp = Date().timeIntervalSince1970
        print("💓 [KEEP-ALIVE] Sending battery query at \(String(format: "%.1f", timestamp))")

        // 发送电池查询命令作为keep-alive心跳
        // 这是一个双向操作（Write + 等待Response），可以有效重置Connection Supervision Timeout
        let batteryCommand = RawBLEDataParser.buildReadBatteryCommand()
        sendCommand(batteryCommand) { result in
            let responseTime = Date().timeIntervalSince1970
            switch result {
            case .success:
                print("✅ [KEEP-ALIVE] Battery command sent at \(String(format: "%.1f", responseTime))")
            case .failure(let error):
                print("❌ [KEEP-ALIVE] Battery query failed: \(error.localizedDescription)")
                print("   [KEEP-ALIVE] Connection may be unstable!")
            }
        }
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
extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        print("📶 Bluetooth状态: \(central.state.rawValue)")

        switch central.state {
        case .poweredOn:
            if let pendingKey = deferredConnectKey {
                print("🔁 蓝牙已就绪，重新发起待处理连接: \(pendingKey)")
                deferredConnectKey = nil
                DispatchQueue.main.async { [weak self] in
                    self?.performConnect(macAddress: pendingKey)
                }
            }
            if pendingCoreBluetoothScan || (currentConnectionStatus == .scanning && !isScanning) {
                startCoreBluetoothScanIfPossible()
            }
        default:
            isScanning = false
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String : Any],
                        rssi RSSI: NSNumber) {
        handleDiscoveredPeripheral(peripheral,
                                   advertisementData: advertisementData,
                                   rssi: RSSI)
    }

    // 连接成功（对齐Android onConnectionStateChange - newState == 2）
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        print("✅ [CONNECT] GATT连接成功: \(peripheral.name ?? "Unknown")")
        print("✅ [CONNECT] UUID: \(peripheral.identifier)")
        print("✅ [CONNECT] 时间: \(Date())")

        retryCount = 0  // ✅ 重置重试计数（连接成功）
        stopConnectionTimeoutTimer()  // ✅ 停止连接超时定时器

        // 🔧 DEBUG：重置数据接收监控变量
        dataReceiveCount = 0
        dataReceiveStartTime = nil
        lastDataReceiveTime = nil
        print("📊 [CONNECT] 数据监控已重置")

        updateConnectionStatus(.gattConnected,
                                macAddress: deviceKey(for: peripheral),
                                deviceName: peripheral.name,
                                peripheralUUID: peripheral.identifier,
                                updateDeviceInfo: true)

        // ✅ 优化：减少延迟到1秒（原来2秒太长）
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            print("🔍 [状态3] 开始发现服务...")
            let serviceKey = self.deviceKey(for: peripheral)
            self.updateConnectionStatus(.serviceConnecting,
                                        macAddress: serviceKey,
                                        deviceName: peripheral.name,
                                        peripheralUUID: peripheral.identifier,
                                        updateDeviceInfo: true)

            // 发现服务（对齐Android line 171: mBluetoothGatt.discoverServices()）
            peripheral.discoverServices([self.RBL_SERVICE, self.RBL_SERVICE_ECG])
        }
    }

    // 连接失败（对齐Android onConnectionStateChange - newState == 0）
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("❌ 连接失败: \(error?.localizedDescription ?? "Unknown error")")
        stopConnectionTimeoutTimer()  // ✅ 停止连接超时定时器

        // 自动重试（对齐Android line 154-159）
        if retryCount < maxRetryCount {
            retryCount += 1
            print("🔄 重试连接 (\(retryCount)/\(maxRetryCount))...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, let mac = self.peripheralMacMapping[peripheral.identifier] else { return }
                self.performConnect(macAddress: mac)
            }
        } else {
            updateConnectionStatus(.disconnected,
                                    macAddress: deviceKey(for: peripheral),
                                    deviceName: peripheral.name,
                                    updateDeviceInfo: true)
        }
    }

    // 连接断开（对齐Android onConnectionStateChange - newState == 0）
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let disconnectTime = Date()
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        print("🔌 [DISCONNECT] 连接断开: \(peripheral.name ?? "Unknown")")
        print("🔌 [DISCONNECT] UUID: \(peripheral.identifier)")
        print("🔌 [DISCONNECT] 时间: \(disconnectTime)")
        print("🔌 [DISCONNECT] 当前连接状态: \(currentConnectionStatus)")
        print("🔌 [DISCONNECT] RSSI (最后读取): \(currentRSSI) dBm")

        // 🔧 DEBUG：打印断开前的统计信息
        if let startTime = dataReceiveStartTime {
            let duration = disconnectTime.timeIntervalSince(startTime)
            print("📊 [DISCONNECT] 连接持续时间: \(String(format: "%.1f", duration))s")
            print("📊 [DISCONNECT] 接收数据包总数: \(dataReceiveCount)")
            if duration > 0 {
                print("📊 [DISCONNECT] 平均数据率: \(String(format: "%.1f", Double(dataReceiveCount) / duration)) pkt/s")
            }
            // 🔧 新增：打印最后一次数据接收时间
            if let lastTime = lastDataReceiveTime {
                let timeSinceLastData = disconnectTime.timeIntervalSince(lastTime)
                print("📊 [DISCONNECT] 距离最后一次数据接收: \(String(format: "%.3f", timeSinceLastData))s")
            }
        } else {
            print("📊 [DISCONNECT] 断开前未接收到任何数据")
        }

        stopConnectionTimeoutTimer()  // ✅ 停止连接超时定时器

        if let error = error {
            print("❌ [DISCONNECT] 原因: \(error.localizedDescription)")
            print("❌ [DISCONNECT] 错误代码: \((error as NSError).code)")
            print("❌ [DISCONNECT] 错误域: \((error as NSError).domain)")

            // 🔧 新增：详细分析断连原因
            let nsError = error as NSError
            switch nsError.code {
            case 6:
                print("🔍 [DISCONNECT] 分析：连接超时 (CBError.connectionTimeout)")
            case 7:
                print("🔍 [DISCONNECT] 分析：外设断开连接 (CBError.peripheralDisconnected)")
            case 10:
                print("🔍 [DISCONNECT] 分析：连接被系统终止 (CBError.connectionFailed)")
            default:
                print("🔍 [DISCONNECT] 分析：其他错误码 \(nsError.code)")
            }

            // ✅ 优化：分析断连原因，决定是否自动重连
            // CBError.Code.connectionTimeout = 6
            // CBError.Code.peripheralDisconnected = 7
            // 如果是意外断开（非用户主动断开），尝试自动重连
            if nsError.code == 6 || nsError.code == 7 {
                if retryCount < maxRetryCount {
                    retryCount += 1
                    print("🔄 检测到意外断开，尝试自动重连 (\(retryCount)/\(maxRetryCount))...")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                        guard let self = self, let mac = self.peripheralMacMapping[peripheral.identifier] else { return }
                        self.performConnect(macAddress: mac)
                    }
                    return
                } else {
                    print("❌ [DISCONNECT] 已达到最大重试次数，不再尝试重连")
                }
            }
        } else {
            print("✅ [DISCONNECT] 正常断开（用户主动或设备端断开，无错误）")
        }

        updateConnectionStatus(.disconnected,
                                macAddress: deviceKey(for: peripheral),
                                deviceName: peripheral.name,
                                peripheralUUID: peripheral.identifier,
                                updateDeviceInfo: true)

        // 清理状态
        stopRSSITimer()  // ✅ 停止RSSI定时器
        stopKeepAliveTimer()  // ✅ 停止Keep-Alive定时器
        connectedPeripheral = nil
        rxCharacteristic = nil
        txCharacteristic = nil
        retryCount = 0  // ✅ 重置重试计数
    }

    // 支持后台恢复（对齐Android Service后台运行）
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String : Any]) {
        if let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
            for peripheral in peripherals {
                peripheral.delegate = self
                connectedPeripheral = peripheral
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
            commandCompletion?(.failure(error))
            commandCompletion = nil
        } else {
            print("✅ 命令发送成功")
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
            startRSSITimer()
            startKeepAliveTimer()  // 额外的keep-alive保障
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

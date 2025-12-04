//
//  SettingsView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_ring_settings.xml
//

import SwiftUI
import Combine

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var viewModel = SettingsViewModel()

    var body: some View {
        NavigationView {
            // 可滚动内容
            ScrollView {
                VStack(spacing: 16) {
                    // 当前选中的设备信息
                    CurrentDeviceCard(viewModel: viewModel)

                    // 设备扫描卡片
                    DeviceScanningCard(viewModel: viewModel)

                    // 设备列表卡片
                    DeviceListCard(viewModel: viewModel)

                    // 云端同步设置卡片
                    CloudSyncSettingsCard(viewModel: viewModel)

                    // 帮助信息卡片
                    HelpInformationCard()
                }
                .padding(16)
            }
            .onTapGesture {
                // ✅ 点击空白区域收起键盘
                hideKeyboard()
            }
            .background(Color.background)
            .navigationTitle("Ring Device Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { dismiss() }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Back")
                        }
                    }
                }
            }
        }
        .onDisappear {
            // 离开页面时停止扫描
            viewModel.stopScanning()
            // 对齐Android line 423-427 onPause: 页面失去焦点时保存设置
            viewModel.saveSettings()
        }
    }
}

// MARK: - Current Device Card
struct CurrentDeviceCard: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Currently Selected Device")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color.textPrimary)

            Text(viewModel.selectedDevice?.name ?? "Selected Device: None")
                .font(.system(size: 14))
                .foregroundColor(Color.textSecondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.statusConnected.opacity(0.1))
                .cornerRadius(4)
        }
        .padding(16)
        .background(Color.white)
    }
}

// MARK: - Device Scanning Card
struct DeviceScanningCard: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Device Scanning")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color.textPrimary)

            Text("Click the button below to start scanning for nearby Bluetooth devices")
                .font(.system(size: 12))
                .foregroundColor(Color.textSecondary)

            Button(action: {
                // 对齐Android: 点击一次开始扫描，再点击一次停止扫描
                if viewModel.isScanning {
                    viewModel.stopScanning()
                } else {
                    viewModel.startScanning()
                }
            }) {
                Text(viewModel.isScanning ? "Stop Scan" : "Start Scan")
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(viewModel.isScanning ? Color.red.opacity(0.7) : Color.blue)
                    .cornerRadius(6)
            }
        }
        .padding(16)
        .background(Color.white)
    }
}

// MARK: - Device List Card
struct DeviceListCard: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Discovered Devices")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                Spacer()

                Text("\(viewModel.devices.count) devices")
                    .font(.system(size: 12))
                    .foregroundColor(Color.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(4)
            }

            Divider()

            if viewModel.devices.isEmpty {
                VStack(spacing: 4) {
                    Text("No devices found")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)

                    Text("Please click the scan button above to start searching")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(viewModel.devices) { device in
                            DeviceRow(device: device) {
                                viewModel.selectDevice(device)
                            }
                        }
                    }
                }
                .frame(height: 180)
            }
        }
        .padding(16)
        .background(Color.white)
    }
}

// MARK: - Device Row
struct DeviceRow: View {
    let device: BluetoothDevice
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color.textPrimary)

                    Text(device.macAddress)
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                }

                Spacer()

                Text("RSSI: \(device.rssi)")
                    .font(.system(size: 12))
                    .foregroundColor(Color.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(Color.textSecondary)
            }
            .padding(12)
            .background(Color.background)
            .cornerRadius(6)
        }
    }
}

// MARK: - Cloud Sync Settings Card
struct CloudSyncSettingsCard: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("☁️ Cloud Sync Settings")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color.textPrimary)

            // 服务器地址输入
            VStack(alignment: .leading, spacing: 8) {
                Text("Server Address")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)

                TextField("https://your-domain.com/api", text: $viewModel.serverUrl)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .textFieldStyle(CustomTextFieldStyle())
                    .onChange(of: viewModel.serverUrl) { _ in
                        // 对齐Android line 174-178: 文本变化时防抖保存（0.5秒内无新输入则保存）
                        viewModel.saveSettingsDebounced()
                    }
                    .onSubmit {
                        // 用户按回车时立即保存（取消防抖等待）
                        viewModel.saveSettings()
                    }
            }

            // API密钥输入
            VStack(alignment: .leading, spacing: 8) {
                Text("API Key (Optional)")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)

                SecureField("API key, leave empty to disable authentication", text: $viewModel.apiKey)
                    .textFieldStyle(CustomTextFieldStyle())
                    .onChange(of: viewModel.apiKey) { _ in
                        // 对齐Android line 180-184: 文本变化时防抖保存（0.5秒内无新输入则保存）
                        viewModel.saveSettingsDebounced()
                    }
                    .onSubmit {
                        // 用户按回车时立即保存（取消防抖等待）
                        viewModel.saveSettings()
                    }
            }

            // 云端同步开关
            Toggle(isOn: $viewModel.cloudSyncEnabled) {
                Text("Enable Cloud Sync")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textPrimary)
            }
            .tint(Color.primary)
            .onChange(of: viewModel.cloudSyncEnabled) { newValue in
                // 对齐Android line 168-171: 开关变化时立即保存
                viewModel.saveSettings()
                viewModel.connectionStatus = "Cloud sync " + (newValue ? "enabled" : "disabled")
            }

            // 测试连接按钮
            Button(action: {
                viewModel.testConnection()
            }) {
                Text("Test Connection")
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Color.statusConnected)
                    .cornerRadius(6)
            }

            // 同步选项
            Text("Sync Options")
                .font(.system(size: 14))
                .foregroundColor(Color.textSecondary)

            HStack(spacing: 8) {
                Button(action: {
                    viewModel.syncOfflineData()
                }) {
                    Text("Sync Offline Data")
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.blue)
                        .cornerRadius(6)
                }

                Button(action: {
                    viewModel.syncOnlineData()
                }) {
                    Text("Sync Online Data")
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.orange)
                        .cornerRadius(6)
                }
            }

            Button(action: {
                viewModel.syncAllData()
            }) {
                Text("Sync All Data")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Color.respiratoryRate)
                    .cornerRadius(6)
            }

            // 登出按钮
            if viewModel.isLoggedIn {
                Button(action: {
                    viewModel.logout()
                }) {
                    Text("Logout")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.red)
                        .cornerRadius(6)
                }
            }

            // 连接状态
            Text(viewModel.connectionStatus)
                .font(.system(size: 12))
                .foregroundColor(Color.textSecondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.statusConnected.opacity(0.1))
                .cornerRadius(4)
        }
        .padding(16)
        .background(Color.white)
    }
}

// MARK: - Help Information Card
struct HelpInformationCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("💡 Instructions")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Color.textPrimary)

            Text("""
            1. Make sure Bluetooth is enabled
            2. Click the scan button to search for devices
            3. Select your device from the list
            4. Configure cloud sync settings if needed
            5. Return to the main screen to connect
            """)
            .font(.system(size: 14))
            .foregroundColor(Color.textSecondary)
            .lineSpacing(4)
        }
        .padding(16)
        .background(Color.white)
    }
}

// MARK: - Settings ViewModel
class SettingsViewModel: ObservableObject {
    @Published var devices: [BluetoothDevice] = []
    @Published var selectedDevice: BluetoothDevice?
    @Published var isScanning = false
    @Published var serverUrl = ""
    @Published var apiKey = ""
    @Published var cloudSyncEnabled = false
    @Published var connectionStatus = "Connection status: Not tested"
    @Published var isLoggedIn = false

    private let bleManager = BLEManager.shared
    private var saveSettingsTask: DispatchWorkItem?  // 防抖用的任务

    init() {
        loadSettings()
        loadSavedDevice()  // 加载已保存的设备
        setupBLEObservers()
    }

    private func setupBLEObservers() {
        // 监听扫描状态（通过连接状态判断）
        bleManager.$currentConnectionStatus
            .map { $0 == .scanning }
            .assign(to: &$isScanning)

        // 监听发现的设备
        bleManager.$scannedDevices
            .assign(to: &$devices)
    }

    func startScanning() {
        bleManager.startScan()
    }

    func stopScanning() {
        bleManager.stopScan()
    }

    func selectDevice(_ device: BluetoothDevice) {
        selectedDevice = device
        saveDeviceSelection(device)
        // 通知主页面刷新设备信息
        NotificationCenter.default.post(name: NSNotification.Name("DeviceSelected"), object: nil)
    }

    func testConnection() {
        // 对齐Android line 367: 先保存当前设置
        saveSettings()

        // 云端连接测试（真实的网络请求）
        connectionStatus = "Connection status: Testing..."

        CloudSyncService.shared.testConnection { [weak self] success, message in
            if success {
                self?.connectionStatus = "Connection status: \(message)"
            } else {
                self?.connectionStatus = "Connection status: \(message)"
            }
        }
    }

    func syncOfflineData() {
        // 对齐Android line 446: 确保设置已保存
        saveSettings()

        connectionStatus = "Syncing offline data..."

        // 调用CloudSyncService的真实上传方法
        CloudSyncService.shared.uploadOfflineFiles(
            userName: getUserName(),
            userDescription: getUserDescription(),
            onProgress: { [weak self] current, total, fileName in
                DispatchQueue.main.async {
                    self?.connectionStatus = "Syncing offline data: \(current)/\(total) - \(fileName)"
                }
            },
            onFileCompleted: nil,
            onAllCompleted: { [weak self] uploaded, failed in
                DispatchQueue.main.async {
                    self?.connectionStatus = "Offline sync completed: \(uploaded) succeeded, \(failed) failed"
                }
            }
        )
    }

    func syncOnlineData() {
        // 对齐Android line 501: 确保设置已保存
        saveSettings()

        connectionStatus = "Syncing online data..."

        // 调用CloudSyncService的真实上传方法
        CloudSyncService.shared.uploadOnlineFiles(
            userName: getUserName(),
            userDescription: getUserDescription(),
            onProgress: { [weak self] current, total, fileName in
                DispatchQueue.main.async {
                    self?.connectionStatus = "Syncing online data: \(current)/\(total) - \(fileName)"
                }
            },
            onFileCompleted: nil,
            onAllCompleted: { [weak self] uploaded, failed in
                DispatchQueue.main.async {
                    self?.connectionStatus = "Online sync completed: \(uploaded) succeeded, \(failed) failed"
                }
            }
        )
    }

    func syncAllData() {
        // 对齐Android line 556: 确保设置已保存
        saveSettings()

        connectionStatus = "Syncing all data..."

        // 调用CloudSyncService的真实上传方法
        CloudSyncService.shared.uploadAllFiles(
            userName: getUserName(),
            userDescription: getUserDescription(),
            onProgress: { [weak self] current, total, fileName in
                DispatchQueue.main.async {
                    self?.connectionStatus = "Syncing all data: \(current)/\(total) - \(fileName)"
                }
            },
            onFileCompleted: nil,
            onAllCompleted: { [weak self] uploaded, failed in
                DispatchQueue.main.async {
                    self?.connectionStatus = "All sync completed: \(uploaded) succeeded, \(failed) failed"
                }
            }
        )
    }

    // 获取用户名（对齐Android line 597-600）
    private func getUserName() -> String {
        return UserDefaults.standard.string(forKey: "UserInfo.user_name") ?? ""
    }

    // 获取用户描述（对齐Android line 602-605）
    private func getUserDescription() -> String {
        return UserDefaults.standard.string(forKey: "UserInfo.user_description") ?? ""
    }

    func logout() {
        // 对齐Android line 613-619: 清除登录信息
        CloudSyncService.shared.clearLoginInfo()
        isLoggedIn = false
        connectionStatus = "Connection status: Logged out successfully"
        print("Settings: User logged out")
    }

    // 加载设置（对齐Android SharedPreferences）
    private func loadSettings() {
        serverUrl = UserDefaults.standard.string(forKey: "serverUrl") ?? ""
        apiKey = UserDefaults.standard.string(forKey: "apiKey") ?? ""
        cloudSyncEnabled = UserDefaults.standard.bool(forKey: "cloudSyncEnabled")
        isLoggedIn = UserDefaults.standard.bool(forKey: "isLoggedIn")
    }

    // 保存设置到UserDefaults（对齐Android line 337-361 saveCloudSettings）
    func saveSettings() {
        // 取消防抖任务（如果有），因为现在要立即保存
        saveSettingsTask?.cancel()

        let serverUrlToSave = serverUrl.trimmingCharacters(in: .whitespaces)

        // 保存到UserDefaults（对齐Android CloudConfig setters）
        UserDefaults.standard.set(serverUrlToSave, forKey: "serverUrl")
        UserDefaults.standard.set(apiKey, forKey: "apiKey")
        UserDefaults.standard.set(cloudSyncEnabled, forKey: "cloudSyncEnabled")

        // 更新CloudSyncService的同步状态（修复Dashboard显示问题）
        var newStatus = CloudSyncService.shared.syncStatus
        newStatus.isEnabled = cloudSyncEnabled
        newStatus.statusText = cloudSyncEnabled ? "Cloud sync enabled" : "Cloud sync disabled"
        CloudSyncService.shared.syncStatus = newStatus

        print("Settings saved: serverUrl=\(serverUrlToSave), cloudSyncEnabled=\(cloudSyncEnabled)")
    }

    // 防抖保存（用于TextField的onChange，避免频繁保存）
    func saveSettingsDebounced() {
        // 取消之前的保存任务
        saveSettingsTask?.cancel()

        // 创建新的保存任务，0.5秒后执行
        let task = DispatchWorkItem { [weak self] in
            self?.saveSettings()
        }
        saveSettingsTask = task

        // 延迟执行
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: task)
    }

    // 保存设备选择（对齐Android line 298-302）
    private func saveDeviceSelection(_ device: BluetoothDevice) {
        // 保存设备信息到UserDefaults，对应Android的SharedPreferences
        UserDefaults.standard.set(device.name, forKey: "device_name")
        UserDefaults.standard.set(device.macAddress, forKey: "mac_address")
        UserDefaults.standard.set(device.peripheralUUID, forKey: "peripheral_uuid")
        print("设备信息已保存: \(device.name) (\(device.macAddress))")
    }

    // 加载已保存的设备（对齐Android line 188-196）
    private func loadSavedDevice() {
        let savedName = UserDefaults.standard.string(forKey: "device_name") ?? ""
        let savedMac = UserDefaults.standard.string(forKey: "mac_address") ?? ""
        let savedPeripheralUUID = UserDefaults.standard.string(forKey: "peripheral_uuid") ?? ""

        if !savedMac.isEmpty {
            selectedDevice = BluetoothDevice(
                name: savedName.isEmpty ? "Unknown" : savedName,
                macAddress: savedMac,
                peripheralUUID: savedPeripheralUUID,
                rssi: 0,
                isConnected: false
            )
            print("已加载保存的设备: \(savedName) (\(savedMac))")
        }
    }
}

#Preview {
    SettingsView()
}

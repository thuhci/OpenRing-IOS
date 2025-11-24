//
//  DeviceModels.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//

import Foundation

// MARK: - 蓝牙设备模型
struct BluetoothDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let macAddress: String
    let peripheralUUID: String  // CoreBluetooth外设UUID，用于连接
    var rssi: Int
    var isConnected: Bool

    init(id: UUID = UUID(), name: String, macAddress: String, peripheralUUID: String = "", rssi: Int = 0, isConnected: Bool = false) {
        self.id = id
        self.name = name
        self.macAddress = macAddress
        self.peripheralUUID = peripheralUUID
        self.rssi = rssi
        self.isConnected = isConnected
    }
}

// MARK: - 连接状态（完全对齐Android BLEService 11级状态机）
enum ConnectionStatus: String, CaseIterable {
    // 对齐Android line 73-84
    case gattConnecting = "GATT Connecting..."          // 1: CONNECT_STATE_GATT_CONNECTING
    case gattConnected = "GATT Connected"               // 2: CONNECT_STATE_GATT_CONNECTED
    case serviceConnecting = "Discovering Services..."  // 3: CONNECT_STATE_SERVICE_CONNECTING
    case serviceConnected = "Services Discovered"       // 4: CONNECT_STATE_SERVICE_CONNECTED
    case writeConnecting = "Setting up Write..."        // 5: CONNECT_STATE_WRITE_CONNECTING
    case respondConnecting = "Setting up Notify..."     // 6: CONNECT_STATE_RESPOND_CONNECTING
    case connected = "Connected"                        // 7: CONNECT_STATE_SUCCESS
    case serviceDisconnected = "Services Lost"          // 8: CONNECT_STATE_SERVICE_DISCONNECTED
    case writeDisconnected = "Write Failed"             // 9: CONNECT_STATE_WRITE_DISCONNECTED
    case respondDisconnected = "Notify Failed"          // 10: CONNECT_STATE_RESPOND_DISCONNECTED
    case disconnected = "Disconnected"                  // 11: CONNECT_STATE_DISCONNECTED

    // 额外状态
    case scanning = "Scanning..."
    case connecting = "Connecting..."

    // 便捷属性
    var isConnected: Bool {
        return self == .connected
    }

    var isConnecting: Bool {
        return [.gattConnecting, .gattConnected, .serviceConnecting, .serviceConnected, .writeConnecting, .respondConnecting, .connecting].contains(self)
    }

    var rawValue: String {
        switch self {
        case .gattConnecting: return "GATT Connecting..."
        case .gattConnected: return "GATT Connected"
        case .serviceConnecting: return "Discovering Services..."
        case .serviceConnected: return "Services Discovered"
        case .writeConnecting: return "Setting up Write..."
        case .respondConnecting: return "Setting up Notify..."
        case .connected: return "Connected"
        case .serviceDisconnected: return "Services Lost"
        case .writeDisconnected: return "Write Failed"
        case .respondDisconnected: return "Notify Failed"
        case .disconnected: return "Disconnected"
        case .scanning: return "Scanning..."
        case .connecting: return "Connecting..."
        }
    }
}

// MARK: - 设备信息
struct DeviceInfo: Equatable {
    var ringId: String
    var macAddress: String
    var peripheralUUID: String?
    var version: String
    var batteryLevel: Int
    var connectionStatus: ConnectionStatus

    // 无占位符数据，设备信息应该从实际连接中获取
}

// MARK: - 生命体征数据
struct VitalSigns: Equatable {
    var heartRate: Int?
    var bloodPressureSys: Int?
    var bloodPressureDia: Int?
    var spo2: Int?
    var respiratoryRate: Int?
    var signalQuality: SignalQuality
    var lastUpdate: Date

    // 初始空状态，数据应该从实际测量中获取
    static var initial: VitalSigns {
        VitalSigns(
            heartRate: nil,
            bloodPressureSys: nil,
            bloodPressureDia: nil,
            spo2: nil,
            respiratoryRate: nil,
            signalQuality: .noSignal,
            lastUpdate: Date()
        )
    }
}

// MARK: - 信号质量
enum SignalQuality: String {
    case excellent = "Excellent"
    case good = "Good"
    case fair = "Fair"
    case poor = "Poor"
    case noSignal = "No Signal"

    var color: String {
        switch self {
        case .excellent: return "4CAF50"
        case .good: return "8BC34A"
        case .fair: return "FFC107"
        case .poor: return "FF5722"
        case .noSignal: return "9E9E9E"
        }
    }
}

// MARK: - 传感器数据
struct SensorData: Equatable {
    var ppgGreen: [Double]
    var ppgIR: [Double]
    var ppgRed: [Double]
    var accelX: [Double]
    var accelY: [Double]
    var accelZ: [Double]
    var gyroX: [Double]
    var gyroY: [Double]
    var gyroZ: [Double]
    var temp0: [Double]
    var temp1: [Double]
    var temp2: [Double]
    var hrWave: [Double]

    static var empty: SensorData {
        SensorData(
            ppgGreen: [],
            ppgIR: [],
            ppgRed: [],
            accelX: [],
            accelY: [],
            accelZ: [],
            gyroX: [],
            gyroY: [],
            gyroZ: [],
            temp0: [],
            temp1: [],
            temp2: [],
            hrWave: []
        )
    }
}

// MARK: - 云端同步状态
struct CloudSyncStatus: Equatable {
    var isEnabled: Bool
    var uploadedCount: Int
    var pendingCount: Int
    var failedCount: Int
    var statusText: String
    var isUploading: Bool
    var uploadProgress: Double

    static var initial: CloudSyncStatus {
        CloudSyncStatus(
            isEnabled: false,
            uploadedCount: 0,
            pendingCount: 0,
            failedCount: 0,
            statusText: "Cloud sync disabled",
            isUploading: false,
            uploadProgress: 0.0
        )
    }
}

// MARK: - 用户信息
struct UserInfo: Codable, Equatable {
    var userId: String?
    var email: String?
    var username: String?
    var role: String?
    var token: String?
    var userName: String
    var userDescription: String

    static var empty: UserInfo {
        UserInfo(
            userId: nil,
            email: nil,
            username: nil,
            role: nil,
            token: nil,
            userName: "",
            userDescription: ""
        )
    }
}

// MARK: - 文件信息
struct FileInfo: Identifiable, Equatable {
    let id: UUID
    var fileName: String
    var fileSize: Int
    var fileType: Int
    var userId: String?
    var timestamp: String
    var isSelected: Bool
    var uploadStatus: UploadStatus

    init(id: UUID = UUID(), fileName: String, fileSize: Int, isSelected: Bool = false, uploadStatus: UploadStatus = .pending) {
        self.id = id
        self.fileName = fileName
        self.fileSize = fileSize
        self.fileType = 0
        self.userId = nil
        self.timestamp = "--"
        self.isSelected = isSelected
        self.uploadStatus = uploadStatus
        parseMetadataFromFileName()
    }

    mutating func parseMetadataFromFileName() {
        let sanitized = fileName.replacingOccurrences(of: ".bin", with: "")
        let parts = sanitized.split(separator: "_")
        guard parts.count >= 3 else { return }

        userId = String(parts[0])

        let datePart = String(parts[1])
        var timePart = ""
        if parts.count > 3 {
            for index in 2..<(parts.count - 1) {
                timePart += String(parts[index])
            }
        } else {
            timePart = String(parts[2])
        }
        timestamp = Self.convertUTCToLocal(date: datePart, time: timePart)

        if let last = parts.last, let type = Int(last) {
            fileType = type
        }
    }

    var fileTypeDescription: String {
        switch fileType {
        case 1: return "3-Axis Accelerometer"
        case 2: return "6-Axis Motion"
        case 3: return "PPG IR+Red+Motion"
        case 4: return "PPG Green"
        case 5: return "PPG IR"
        case 6: return "Temperature"
        case 7: return "Full Multimodal"
        case 8: return "PPG Green+Motion"
        default: return "Unknown"
        }
    }

    var formattedSize: String {
        if fileSize < 1024 {
            return "\(fileSize) B"
        } else if fileSize < 1024 * 1024 {
            return String(format: "%.1f KB", Double(fileSize) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(fileSize) / (1024.0 * 1024.0))
        }
    }

    private static func convertUTCToLocal(date: String, time: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd HHmmss"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let trimmedTime = time.count >= 6 ? String(time.prefix(6)) : time
        if let parsed = formatter.date(from: "\(date) \(trimmedTime)") {
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return formatter.string(from: parsed)
        }
        return "--"
    }
}

// MARK: - 上传状态
enum UploadStatus: String {
    case pending = "pending"
    case uploaded = "uploaded"
    case failed = "failed"
}

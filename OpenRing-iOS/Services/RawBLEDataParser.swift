//
//  RawBLEDataParser.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  完全复刻自 Android NotificationHandler.java 的原始蓝牙数据解析
//  直接解析30字节传感器数据包，不依赖SDK封装
//

import Foundation

/// 原始蓝牙数据解析器（完全按照Android实现）
class RawBLEDataParser {

    /// 完整传感器数据结构（12通道）
    struct FullSensorData {
        let green: UInt32
        let red: UInt32
        let ir: UInt32
        let accX: Int16
        let accY: Int16
        let accZ: Int16
        let gyroX: Int16
        let gyroY: Int16
        let gyroZ: Int16
        let temp0: Int16
        let temp1: Int16
        let temp2: Int16
        let timestamp: Int64
    }

    /// 实时波形数据帧结构
    struct RealtimeWaveformFrame {
        let frameId: UInt8
        let seq: UInt8
        let dataNum: UInt8
        let frameTimestamp: UInt64
        let sensorData: [FullSensorData]
    }

    // MARK: - 数据包解析（完全按照Android line 1008-1105）

    /// 解析实时波形数据包
    /// - Parameter data: 原始蓝牙数据包
    /// - Returns: 解析后的波形帧数据
    static func parseRealtimeWaveformData(_ data: Data) -> RealtimeWaveformFrame? {
        guard data.count >= 14 else {
            print("Invalid realtime waveform packet length: \(data.count)")
            return nil
        }

        // 对齐Android line 1017-1018
        let seq = data[4]  // Sequence number
        let dataNum = data[5]  // Data count

        // 对齐Android line 1023
        let expectedLength = 4 + 10 + Int(dataNum) * 30
        guard data.count >= expectedLength else {
            print("Incomplete realtime data. Expected: \(expectedLength), Got: \(data.count)")
            return nil
        }

        // 对齐Android line 1031：读取时间戳
        let frameTimestamp = readUInt64LE(data, offset: 6)

        // 解析每个30字节数据点（对齐Android line 1037-1049）
        var sensorDataArray: [FullSensorData] = []
        for i in 0..<min(Int(dataNum), 20) {  // 限制最多20个点
            let offset = 4 + 10 + i * 30

            guard offset + 30 <= data.count else {
                print("Incomplete data point \(i)")
                break
            }

            if let sensorData = parseRealtimeDataPoint(data, offset: offset) {
                sensorDataArray.append(sensorData)
            }
        }

        return RealtimeWaveformFrame(
            frameId: data[0],
            seq: seq,
            dataNum: dataNum,
            frameTimestamp: frameTimestamp,
            sensorData: sensorDataArray
        )
    }

    /// 解析单个30字节传感器数据点（完全对齐Android line 1058-1105）
    /// - Parameters:
    ///   - data: 原始数据包
    ///   - offset: 当前数据点偏移量
    /// - Returns: 完整传感器数据
    private static func parseRealtimeDataPoint(_ data: Data, offset: Int) -> FullSensorData? {
        guard offset + 30 <= data.count else { return nil }

        // PPG数据（前12字节，每个4字节）- 对齐Android line 1060-1063
        let green = readUInt32LE(data, offset: offset)
        let red = readUInt32LE(data, offset: offset + 4)
        let ir = readUInt32LE(data, offset: offset + 8)

        // 加速度计数据（12-17字节，每个2字节有符号）- 对齐Android line 1065-1068
        let accX = readInt16LE(data, offset: offset + 12)
        let accY = readInt16LE(data, offset: offset + 14)
        let accZ = readInt16LE(data, offset: offset + 16)

        // 陀螺仪数据（18-23字节，每个2字节有符号）- 对齐Android line 1070-1073
        let gyroX = readInt16LE(data, offset: offset + 18)
        let gyroY = readInt16LE(data, offset: offset + 20)
        let gyroZ = readInt16LE(data, offset: offset + 22)

        // 温度数据（24-29字节，每个2字节有符号）- 对齐Android line 1075-1078
        let temp0 = readInt16LE(data, offset: offset + 24)
        let temp1 = readInt16LE(data, offset: offset + 26)
        let temp2 = readInt16LE(data, offset: offset + 28)

        let timestamp = Int64(Date().timeIntervalSince1970 * 1000)

        return FullSensorData(
            green: green,
            red: red,
            ir: ir,
            accX: accX,
            accY: accY,
            accZ: accZ,
            gyroX: gyroX,
            gyroY: gyroY,
            gyroZ: gyroZ,
            temp0: temp0,
            temp1: temp1,
            temp2: temp2,
            timestamp: timestamp
        )
    }

    // MARK: - 工具函数（对齐Android line 618-647）

    /// 读取UInt32小端序（对齐Android line 618-626）
    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }

        return UInt32(data[offset]) |
               (UInt32(data[offset + 1]) << 8) |
               (UInt32(data[offset + 2]) << 16) |
               (UInt32(data[offset + 3]) << 24)
    }

    /// 读取Int16小端序（对齐Android line 631-636）
    private static func readInt16LE(_ data: Data, offset: Int) -> Int16 {
        guard offset + 2 <= data.count else { return 0 }

        let value = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
        return Int16(bitPattern: value)
    }

    /// 读取UInt64小端序（对齐Android line 641-650）
    private static func readUInt64LE(_ data: Data, offset: Int) -> UInt64 {
        guard offset + 8 <= data.count else { return 0 }

        var result: UInt64 = 0
        for i in 0..<8 {
            result |= UInt64(data[offset + i]) << (i * 8)
        }
        return result
    }

    // MARK: - 命令构建（对齐Android命令格式）

    private static var currentFrameId: UInt8 = 0

    private static func nextFrameId() -> UInt8 {
        let id = currentFrameId
        currentFrameId = (currentFrameId &+ 1) & 0xFF
        return id
    }

    /// 构建测量启动命令（完全对齐Android NotificationHandler.java line 490-512）
    static func buildStartMeasurementCommand(duration: Int,
                                            ledGreen: Int = 20,
                                            ledIR: Int = 20,
                                            ledRed: Int = 20,
                                            collectFreq: Int = 0) -> Data {
        // Android使用LmAPI.CUSTOMIZE_CMD发送11字节原始命令
        // Command format: Frame Type(1) + Frame ID(1) + Cmd(1) + Subcmd(1) + Data(7)
        var command = Data()

        command.append(0x00)  // Frame Type (对齐Android line 494)
        command.append(nextFrameId())  // Frame ID (对齐Android line 495)
        command.append(0x3C)  // Cmd - 心率相关命令 (对齐Android line 496)
        command.append(0x00)  // Subcmd - 开始采集 (对齐Android line 497)

        // Data part (7 bytes) - 对齐Android line 500-506
        command.append(UInt8(duration & 0xFF))        // Collection time
        command.append(UInt8(collectFreq & 0xFF))     // Collection frequency
        command.append(UInt8(ledGreen & 0xFF))        // Green LED current
        command.append(UInt8(ledIR & 0xFF))           // IR LED current
        command.append(UInt8(ledRed & 0xFF))          // Red LED current
        command.append(0x01)  // Progress response (true)
        command.append(0x01)  // Waveform response (true)

        // 直接返回11字节裸命令，不加AA...55包装
        return command
    }

    /// 构建停止采集命令（完全对齐Android NotificationHandler.java line 514-528）
    static func buildStopMeasurementCommand() -> Data {
        // Heart rate stop collection command format: Frame Type(1) + Frame ID(1) + Cmd(1) + Subcmd(1)
        // Request command: 00[FrameID]3C04
        var command = Data()

        command.append(0x00)  // Frame Type (对齐Android line 519)
        command.append(nextFrameId())  // Frame ID (对齐Android line 520)
        command.append(0x3C)  // Cmd (对齐Android line 521)
        command.append(0x04)  // Subcmd - stop collection (对齐Android line 522)

        // 直接返回4字节裸命令
        return command
    }

    /// 构建运动测试启动命令（严格对齐Android NotificationHandler line 545-576）
    static func buildStartExerciseCommand(totalDuration: Int, segmentDuration: Int) -> Data {
        var command = Data()
        command.append(0x00)  // Frame Type (对齐Android line 549)
        command.append(0x44)  // Frame ID = 68 固定值（对齐Android line 550）
        command.append(0x38)  // CMD: Exercise (对齐Android line 551)
        command.append(0x01)  // Subcmd: Start exercise (对齐Android line 552)

        // Data part: sport_mode(2 bytes) + time(4 bytes) + slice_storage_time(4 bytes)
        // 对齐Android line 554-570

        // sport_mode (2 bytes, little endian) - 对齐Android line 556-558
        let sportMode: UInt16 = 1
        command.append(contentsOf: withUnsafeBytes(of: sportMode.littleEndian) { Array($0) })

        // time (4 bytes, little endian) - total duration (对齐Android line 561-564)
        let totalDur = UInt32(totalDuration)
        command.append(contentsOf: withUnsafeBytes(of: totalDur.littleEndian) { Array($0) })

        // slice_storage_time (4 bytes, little endian) - segment duration (对齐Android line 567-570)
        let segmentDur = UInt32(segmentDuration)
        command.append(contentsOf: withUnsafeBytes(of: segmentDur.littleEndian) { Array($0) })

        // 直接返回裸命令
        return command
    }

    /// 构建运动测试停止命令（对齐Android NotificationHandler line 579-590）
    static func buildStopExerciseCommand() -> Data {
        var command = Data()
        command.append(0x00)  // Frame Type
        command.append(nextFrameId())  // Frame ID
        command.append(0x38)  // CMD: Exercise
        command.append(0x03)  // Subcmd: Stop exercise

        // 直接返回裸命令
        return command
    }

    /// 文件列表命令（Cmd 0x36, Subcmd 0x10）
    static func buildFileListCommand() -> Data {
        var raw = Data()
        raw.append(0x00)
        raw.append(nextFrameId())
        raw.append(0x36)
        raw.append(0x10)
        return wrapCommand(raw)
    }

    /// 文件下载命令（Cmd 0x36, Subcmd 0x11）
    static func buildDownloadFileCommand(fileName: String) -> Data {
        var raw = Data()
        raw.append(0x00)
        raw.append(nextFrameId())
        raw.append(0x36)
        raw.append(0x11)
        if let nameData = fileName.data(using: .utf8) {
            raw.append(nameData)
        }
        return wrapCommand(raw)
    }

    /// 下载全部文件命令（Cmd 0x36, Subcmd 0x1A, 参数: 0x01）
    static func buildDownloadAllCommand() -> Data {
        var raw = Data()
        raw.append(0x00)
        raw.append(nextFrameId())
        raw.append(0x36)
        raw.append(0x1A)
        raw.append(0x01)
        return wrapCommand(raw)
    }

    /// 格式化文件系统命令（Cmd 0x36, Subcmd 0x13）
    static func buildFormatFileSystemCommand() -> Data {
        var raw = Data()
        raw.append(0x00)
        raw.append(nextFrameId())
        raw.append(0x36)
        raw.append(0x13)
        return wrapCommand(raw)
    }

    /// 构建时间同步命令（Cmd 0x10, Subcmd 0x00）
    static func buildSyncTimeCommand() -> Data {
        var raw = Data()
        raw.append(0x00)  // Frame Type
        raw.append(nextFrameId())  // Frame ID
        raw.append(0x10)  // CMD: Time sync
        raw.append(0x00)  // Subcmd: Update time

        // 添加时间戳（8字节，毫秒级UNIX时间）
        let timestamp = Int64(Date().timeIntervalSince1970 * 1000)
        raw.append(contentsOf: withUnsafeBytes(of: timestamp.littleEndian) { Array($0) })

        // 添加时区（1字节，东8区=8）
        raw.append(0x08)

        return wrapCommand(raw)
    }

    /// 构建时间校准命令（对齐Android NotificationHandler line 604）
    static func buildCalibrateCommand() -> Data {
        var command = Data()
        command.append(0x00)  // Frame Type
        command.append(nextFrameId())  // Frame ID
        command.append(0x10)  // CMD: Time sync
        command.append(0x02)  // Subcmd: Calibrate

        // 直接返回裸命令
        return command
    }

    /// 构建读取电池命令（Cmd 0x12, Subcmd 0x00）
    static func buildReadBatteryCommand() -> Data {
        var raw = Data()
        raw.append(0x00)  // Frame Type
        raw.append(nextFrameId())  // Frame ID
        raw.append(0x12)  // CMD: Battery
        raw.append(0x00)  // Subcmd: Read battery
        return wrapCommand(raw)
    }

    private static func wrapCommand(_ payload: Data) -> Data {
        // 直接返回裸命令，不加AA...55包装
        // Android的LmAPI.CUSTOMIZE_CMD内部会自动加包装
        return payload
    }

    /// 计算校验和
    private static func calculateChecksum(_ data: Data) -> UInt8 {
        var sum: UInt8 = 0
        for byte in data where byte != 0xAA && byte != 0x55 {
            sum = sum &+ byte
        }
        return sum
    }
}

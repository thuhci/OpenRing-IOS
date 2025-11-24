//
//  VitalSignsHistoryManager.swift
//  OpenRing-iOS
//
//  完全对齐 Android VitalSignsHistoryManager.java
//  生理指标历史记录管理器：存储和检索JSON格式的历史数据
//

import Foundation

/// 生理指标历史记录管理器（对齐Android line 1-216）
class VitalSignsHistoryManager {
    private let historyFileName = "vital_signs_history.json"
    private let dateFormat = "yyyy-MM-dd"
    private let timestampFormat = "yyyy-MM-dd'T'HH:mm:ss"

    private var historyFileURL: URL {
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsDirectory.appendingPathComponent(historyFileName)
    }

    // MARK: - 保存记录（对齐Android line 48-67）

    /// 保存单条测量记录
    /// - Parameter record: 生理指标记录
    func saveRecord(_ record: VitalSignsRecord) {
        // 加载现有数据
        var historyData = loadAllRecords()

        // 从时间戳提取日期 (yyyy-MM-dd)
        let date = String(record.timestamp.prefix(10))

        // 添加记录到对应日期的列表
        if historyData[date] == nil {
            historyData[date] = []
        }
        historyData[date]?.append(record)

        // 保存回文件
        saveAllRecords(historyData)

        print("✅ [HistoryManager] Record saved for date: \(date)")
    }

    // MARK: - 加载记录（对齐Android line 72-108）

    /// 从文件加载所有记录
    /// - Returns: 日期 -> 记录列表 的映射
    private func loadAllRecords() -> [String: [VitalSignsRecord]] {
        var result: [String: [VitalSignsRecord]] = [:]

        // 检查文件是否存在
        guard FileManager.default.fileExists(atPath: historyFileURL.path) else {
            return result
        }

        do {
            let data = try Data(contentsOf: historyFileURL)
            let decoder = JSONDecoder()
            result = try decoder.decode([String: [VitalSignsRecord]].self, from: data)
            print("📂 [HistoryManager] Loaded \(result.keys.count) days of records")
        } catch {
            print("❌ [HistoryManager] Error loading records: \(error)")
        }

        return result
    }

    // MARK: - 保存所有记录（对齐Android line 113-144）

    /// 保存所有记录到文件
    /// - Parameter data: 日期 -> 记录列表 的映射
    private func saveAllRecords(_ data: [String: [VitalSignsRecord]]) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            let jsonData = try encoder.encode(data)
            try jsonData.write(to: historyFileURL)
            print("💾 [HistoryManager] All records saved to file")
        } catch {
            print("❌ [HistoryManager] Error saving all records: \(error)")
        }
    }

    // MARK: - 查询记录（对齐Android line 149-170）

    /// 获取特定日期的记录
    /// - Parameter date: 日期字符串 "yyyy-MM-dd"
    /// - Returns: 该日期的所有记录
    func getRecordsForDate(_ date: String) -> [VitalSignsRecord] {
        let allRecords = loadAllRecords()
        return allRecords[date] ?? []
    }

    /// 获取过去7天的记录（包括今天）
    /// - Returns: 日期 -> 记录列表 的映射
    func getRecordsForPastWeek() -> [String: [VitalSignsRecord]] {
        let allRecords = loadAllRecords()
        var weekRecords: [String: [VitalSignsRecord]] = [:]

        let calendar = Calendar.current
        var date = Date()

        for _ in 0..<7 {
            let dateString = formatDate(date)
            weekRecords[dateString] = allRecords[dateString] ?? []
            date = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        }

        return weekRecords
    }

    // MARK: - 计算统计（对齐Android line 176-201）

    /// 计算记录列表的平均值
    /// - Parameter records: 记录列表
    /// - Returns: 平均值记录，如果列表为空则返回nil
    static func calculateAverage(_ records: [VitalSignsRecord]) -> VitalSignsRecord? {
        guard !records.isEmpty else { return nil }

        var sumHr = 0, sumBpSys = 0, sumBpDia = 0, sumSpo2 = 0, sumRr = 0
        let count = records.count

        for record in records {
            sumHr += record.hr
            sumBpSys += record.bp_sys
            sumBpDia += record.bp_dia
            sumSpo2 += record.spo2
            sumRr += record.rr
        }

        var avgRecord = VitalSignsRecord()
        avgRecord.timestamp = String(records[0].timestamp.prefix(10)) // 只保留日期部分
        avgRecord.hr = sumHr / count
        avgRecord.bp_sys = sumBpSys / count
        avgRecord.bp_dia = sumBpDia / count
        avgRecord.spo2 = sumSpo2 / count
        avgRecord.rr = sumRr / count

        return avgRecord
    }

    // MARK: - 工具方法（对齐Android line 206-215）

    /// 获取今天的日期字符串
    /// - Returns: "yyyy-MM-dd" 格式的日期字符串
    static func getTodayDate() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// 获取当前时间戳字符串
    /// - Returns: "yyyy-MM-dd'T'HH:mm:ss" 格式的时间戳
    static func getCurrentTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: Date())
    }

    /// 格式化日期
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = dateFormat
        return formatter.string(from: date)
    }

    /// 获取历史文件路径（用于调试）
    func getHistoryFilePath() -> String {
        return historyFileURL.path
    }
}

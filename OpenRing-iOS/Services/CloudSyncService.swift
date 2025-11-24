//
//  CloudSyncService.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  完全对齐 Android CloudSyncService.java
//  云端同步服务 - 处理用户认证、文件上传、状态跟踪
//

import Foundation
import Combine
import UIKit

/// 云端同步服务（对齐Android CloudSyncService.java）
class CloudSyncService: ObservableObject {
    static let shared = CloudSyncService()

    // MARK: - Constants（对齐Android line 38-42）
    private let HTTP_TIMEOUT: TimeInterval = 30.0  // 30秒
    private let MAX_RETRY_COUNT = 3
    private let RETRY_DELAY: TimeInterval = 5.0  // 5秒

    // 上传状态常量（对齐Android line 44-48）
    private let STATUS_UPLOADED = "uploaded"
    private let STATUS_FAILED = "failed"
    private let STATUS_PENDING = "pending"

    // MARK: - Published Properties
    @Published var syncStatus = CloudSyncStatus.initial
    @Published var isLoggedIn = false
    @Published var currentUser: UserInfo?

    // MARK: - Private Properties
    private var serverURL: String {
        UserDefaults.standard.string(forKey: "serverUrl") ?? ""
    }

    private var apiKey: String {
        UserDefaults.standard.string(forKey: "apiKey") ?? ""
    }

    private var authToken: String? {
        KeychainHelper.shared.get("authToken")
    }

    // 文件状态存储（对齐Android line 53）
    private var uploadStatusStore: UserDefaults {
        UserDefaults.standard
    }

    // MARK: - 类型定义

    /// 文件统计信息（对齐Android FileStatistics line 197-208）
    struct FileStatistics {
        let total: Int
        let uploaded: Int
        let pending: Int
        let failed: Int
    }

    /// 上传进度回调（对齐Android UploadProgressCallback line 56-60）
    typealias UploadProgressCallback = (Int, Int, String) -> Void  // current, total, fileName
    typealias FileCompletedCallback = (String, Bool, String) -> Void  // fileName, success, message
    typealias AllCompletedCallback = (Int, Int) -> Void  // uploaded, failed

    private init() {
        // 延迟检查登录状态和云同步开关状态
        DispatchQueue.main.async { [weak self] in
            self?.checkLoginStatus()
            self?.loadCloudSyncEnabledStatus()
            // 初始化时扫描文件并更新状态
            self?.refreshFileStatus()
        }
    }

    /// 从UserDefaults加载云同步开关状态
    private func loadCloudSyncEnabledStatus() {
        let isEnabled = UserDefaults.standard.bool(forKey: "cloudSyncEnabled")
        syncStatus.isEnabled = isEnabled
        syncStatus.statusText = isEnabled ? "Cloud sync enabled" : "Cloud sync disabled"
        print("CloudSync: Loaded cloudSyncEnabled status: \(isEnabled)")
    }

    // MARK: - 认证
    func login(email: String, password: String, completion: @escaping (Result<UserInfo, Error>) -> Void) {
        guard !serverURL.isEmpty else {
            completion(.failure(NSError(domain: "CloudSync", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "请先配置服务器地址"
            ])))
            return
        }

        guard let url = URL(string: "\(serverURL)/auth/login") else {
            completion(.failure(NSError(domain: "CloudSync", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "服务器地址无效"
            ])))
            return
        }

        var request = URLRequest(url: url, timeoutInterval: HTTP_TIMEOUT)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "email": email,
            "password": password
        ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            completion(.failure(error))
            return
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(error))
                    return
                }

                guard let data = data else {
                    completion(.failure(NSError(domain: "CloudSync", code: -3, userInfo: [
                        NSLocalizedDescriptionKey: "无响应数据"
                    ])))
                    return
                }

                do {
                    // 打印原始响应用于调试
                    if let responseString = String(data: data, encoding: .utf8) {
                        print("CloudSync: Login response: \(responseString)")
                    }

                    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

                    // 对齐Android格式：响应是 {"data": {"user": {...}, "token": "..."}}
                    // Android: LoginActivity.java line 254-264
                    if let dataObj = json?["data"] as? [String: Any],
                       let token = dataObj["token"] as? String,
                       let userObj = dataObj["user"] as? [String: Any],
                       let userId = userObj["userId"] as? String,
                       let email = userObj["email"] as? String {

                        let userInfo = UserInfo(
                            userId: userId,
                            email: email,
                            username: userObj["username"] as? String,
                            role: userObj["role"] as? String,
                            token: token,
                            userName: userObj["username"] as? String ?? "",
                            userDescription: ""
                        )

                        self?.saveUserInfo(userInfo)
                        self?.isLoggedIn = true
                        self?.currentUser = userInfo
                        print("CloudSync: Login successful - userId: \(userId), email: \(email)")
                        completion(.success(userInfo))
                    } else {
                        // 打印错误信息帮助调试
                        print("CloudSync: Login response parsing failed - response: \(String(describing: json))")
                        completion(.failure(NSError(domain: "CloudSync", code: -4, userInfo: [
                            NSLocalizedDescriptionKey: "登录响应格式错误"
                        ])))
                    }
                } catch {
                    print("CloudSync: Login response JSON parsing error: \(error)")
                    completion(.failure(error))
                }
            }
        }.resume()
    }

    func register(email: String, password: String, username: String?, completion: @escaping (Result<UserInfo, Error>) -> Void) {
        guard !serverURL.isEmpty else {
            completion(.failure(NSError(domain: "CloudSync", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "请先配置服务器地址"
            ])))
            return
        }

        guard let url = URL(string: "\(serverURL)/auth/register") else {
            completion(.failure(NSError(domain: "CloudSync", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "服务器地址无效"
            ])))
            return
        }

        var request = URLRequest(url: url, timeoutInterval: HTTP_TIMEOUT)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = [
            "email": email,
            "password": password
        ]
        if let username = username, !username.isEmpty {
            body["username"] = username
        }

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            completion(.failure(error))
            return
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("CloudSync: Register network error: \(error)")
                    completion(.failure(error))
                    return
                }

                guard let data = data else {
                    print("CloudSync: Register no response data")
                    completion(.failure(NSError(domain: "CloudSync", code: -3, userInfo: [
                        NSLocalizedDescriptionKey: "无响应数据"
                    ])))
                    return
                }

                do {
                    // 打印原始响应用于调试
                    if let responseString = String(data: data, encoding: .utf8) {
                        print("CloudSync: Register response: \(responseString)")
                    }

                    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

                    // 对齐Android格式：响应是 {"data": {"user": {...}, "token": "..."}}
                    // Android: LoginActivity.java line 334-344
                    if let dataObj = json?["data"] as? [String: Any],
                       let token = dataObj["token"] as? String,
                       let userObj = dataObj["user"] as? [String: Any],
                       let userId = userObj["userId"] as? String,
                       let emailFromResponse = userObj["email"] as? String {

                        let userInfo = UserInfo(
                            userId: userId,
                            email: emailFromResponse,
                            username: userObj["username"] as? String,
                            role: userObj["role"] as? String,
                            token: token,
                            userName: userObj["username"] as? String ?? "",
                            userDescription: ""
                        )

                        self?.saveUserInfo(userInfo)
                        self?.isLoggedIn = true
                        self?.currentUser = userInfo
                        print("CloudSync: Register successful - userId: \(userId), email: \(emailFromResponse)")
                        completion(.success(userInfo))
                    } else {
                        print("CloudSync: Register response parsing failed - response: \(String(describing: json))")
                        completion(.failure(NSError(domain: "CloudSync", code: -4, userInfo: [
                            NSLocalizedDescriptionKey: "注册响应格式错误"
                        ])))
                    }
                } catch {
                    print("CloudSync: Register response JSON parsing error: \(error)")
                    completion(.failure(error))
                }
            }
        }.resume()
    }

    func logout() {
        KeychainHelper.shared.delete(forKey: "authToken")
        UserDefaults.standard.removeObject(forKey: "userEmail")
        UserDefaults.standard.removeObject(forKey: "userId")
        UserDefaults.standard.removeObject(forKey: "username")
        UserDefaults.standard.set(false, forKey: "isLoggedIn")

        isLoggedIn = false
        currentUser = nil
    }

    // MARK: - 用户信息获取（对齐Android CloudConfig line 166-203）

    /// 获取认证Token（对齐Android line 173-175）
    func getAuthToken() -> String {
        return KeychainHelper.shared.get("authToken") ?? ""
    }

    /// 获取用户ID（对齐Android line 180-182）
    func getUserId() -> String {
        return UserDefaults.standard.string(forKey: "userId") ?? ""
    }

    /// 获取用户邮箱（对齐Android line 187-189）
    func getUserEmail() -> String {
        return UserDefaults.standard.string(forKey: "userEmail") ?? ""
    }

    /// 获取用户名（对齐Android line 194-196）
    func getUserName() -> String {
        return UserDefaults.standard.string(forKey: "username") ?? ""
    }

    /// 获取用户角色（对齐Android line 201-203）
    func getUserRole() -> String {
        return UserDefaults.standard.string(forKey: "userRole") ?? "user"
    }

    /// 保存登录信息（对齐Android line 208-216）
    func saveLoginInfo(token: String, userId: String, email: String, userName: String, role: String) {
        // 保存到Keychain（安全存储敏感信息）
        _ = KeychainHelper.shared.save(token, forKey: "authToken")

        UserDefaults.standard.set(email, forKey: "userEmail")
        UserDefaults.standard.set(userId, forKey: "userId")
        UserDefaults.standard.set(userName, forKey: "username")
        UserDefaults.standard.set(role, forKey: "userRole")
        UserDefaults.standard.set(true, forKey: "isLoggedIn")

        // 更新状态
        isLoggedIn = true
        currentUser = UserInfo(
            userId: userId,
            email: email,
            username: userName,
            role: role,
            token: token,
            userName: userName,
            userDescription: ""
        )
    }

    /// 清除登录信息（对齐Android line 221-228）
    func clearLoginInfo() {
        KeychainHelper.shared.delete(forKey: "authToken")
        UserDefaults.standard.removeObject(forKey: "userEmail")
        UserDefaults.standard.removeObject(forKey: "userId")
        UserDefaults.standard.removeObject(forKey: "username")
        UserDefaults.standard.removeObject(forKey: "userRole")
        UserDefaults.standard.set(false, forKey: "isLoggedIn")

        isLoggedIn = false
        currentUser = nil
    }

    // MARK: - 文件扫描（对齐Android CloudSyncService line 96-143）

    /// 扫描所有本地文件
    func scanLocalFiles() -> [URL] {
        var allFiles: [URL] = []
        allFiles.append(contentsOf: scanOfflineFiles())
        allFiles.append(contentsOf: scanOnlineFiles())
        print("CloudSync: Scanned \(allFiles.count) total local files")
        return allFiles
    }

    /// 扫描离线测量文件（.bin）- 对齐Android /Sample/RingLog/BatchDownloads/
    func scanOfflineFiles() -> [URL] {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let offlineDir = documentsPath.appendingPathComponent("Sample/RingLog/BatchDownloads")

        print("CloudSync: [DEBUG] Scanning offline directory: \(offlineDir.path)")
        print("CloudSync: [DEBUG] Directory exists: \(FileManager.default.fileExists(atPath: offlineDir.path))")

        guard let files = try? FileManager.default.contentsOfDirectory(at: offlineDir, includingPropertiesForKeys: nil) else {
            print("CloudSync: Scanned 0 offline measurement files (.bin) at \(offlineDir.path)")
            return []
        }

        print("CloudSync: [DEBUG] Found \(files.count) total items in offline directory")
        let binFiles = files.filter { !$0.lastPathComponent.hasPrefix(".") && $0.pathExtension == "bin" }
        print("CloudSync: Scanned \(binFiles.count) offline measurement files (.bin)")
        if binFiles.count > 0 {
            print("CloudSync: [DEBUG] Offline files: \(binFiles.map { $0.lastPathComponent })")
        }
        return binFiles
    }

    /// 扫描在线测量文件（MainSession_*.txt）- 对齐Android /Sample/RingLog/
    func scanOnlineFiles() -> [URL] {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let onlineDir = documentsPath.appendingPathComponent("Sample/RingLog")

        print("CloudSync: [DEBUG] Scanning online directory: \(onlineDir.path)")
        print("CloudSync: [DEBUG] Directory exists: \(FileManager.default.fileExists(atPath: onlineDir.path))")

        guard let files = try? FileManager.default.contentsOfDirectory(at: onlineDir, includingPropertiesForKeys: nil) else {
            print("CloudSync: Scanned 0 online measurement files (MainSession_*.txt) at \(onlineDir.path)")
            return []
        }

        print("CloudSync: [DEBUG] Found \(files.count) total items in online directory")
        print("CloudSync: [DEBUG] All items: \(files.map { $0.lastPathComponent })")

        let txtFiles = files.filter {
            let name = $0.lastPathComponent
            let hasPrefix = name.hasPrefix("MainSession_")
            let hasExtension = $0.pathExtension == "txt"
            let notHidden = !name.hasPrefix(".")
            print("CloudSync: [DEBUG] Checking '\(name)': hasPrefix=\(hasPrefix), hasExtension=\(hasExtension), notHidden=\(notHidden)")
            return notHidden && hasPrefix && hasExtension
        }
        print("CloudSync: Scanned \(txtFiles.count) online measurement files (MainSession_*.txt)")
        if txtFiles.count > 0 {
            print("CloudSync: [DEBUG] Online files: \(txtFiles.map { $0.lastPathComponent })")
        }
        return txtFiles
    }

    // MARK: - 文件状态管理（对齐Android line 145-165）

    /// 检查文件是否已上传
    func isFileUploaded(_ fileURL: URL) -> Bool {
        return getFileUploadStatus(fileURL) == STATUS_UPLOADED
    }

    /// 获取文件上传状态
    func getFileUploadStatus(_ fileURL: URL) -> String {
        let key = "upload_status_\(fileURL.path)"
        return uploadStatusStore.string(forKey: key) ?? STATUS_PENDING
    }

    /// 设置文件上传状态
    private func setFileUploadStatus(_ fileURL: URL, status: String) {
        let key = "upload_status_\(fileURL.path)"
        uploadStatusStore.set(status, forKey: key)
    }

    // MARK: - 文件统计（对齐Android line 169-209）

    /// 获取文件统计信息
    func getFileStatistics() -> FileStatistics {
        return getFileStatisticsForList(scanLocalFiles())
    }

    /// 获取离线文件统计信息
    func getOfflineFileStatistics() -> FileStatistics {
        return getFileStatisticsForList(scanOfflineFiles())
    }

    /// 获取在线文件统计信息
    func getOnlineFileStatistics() -> FileStatistics {
        return getFileStatisticsForList(scanOnlineFiles())
    }

    /// 通用文件统计方法
    private func getFileStatisticsForList(_ files: [URL]) -> FileStatistics {
        var uploaded = 0
        var pending = 0
        var failed = 0

        for file in files {
            let status = getFileUploadStatus(file)
            switch status {
            case STATUS_UPLOADED:
                uploaded += 1
            case STATUS_FAILED:
                failed += 1
            default:
                pending += 1
            }
        }

        return FileStatistics(total: files.count, uploaded: uploaded, pending: pending, failed: failed)
    }

    /// 刷新文件同步状态（扫描本地文件并更新Dashboard显示）
    func refreshFileStatus() {
        print("CloudSync: [DEBUG] refreshFileStatus() called")
        let stats = getFileStatistics()
        print("CloudSync: [DEBUG] Stats retrieved - Total: \(stats.total), Uploaded: \(stats.uploaded), Pending: \(stats.pending), Failed: \(stats.failed)")

        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                print("CloudSync: [DEBUG] self is nil in main queue")
                return
            }
            var newStatus = self.syncStatus
            print("CloudSync: [DEBUG] Old status - Uploaded: \(newStatus.uploadedCount), Pending: \(newStatus.pendingCount), Failed: \(newStatus.failedCount)")

            newStatus.uploadedCount = stats.uploaded
            newStatus.pendingCount = stats.pending
            newStatus.failedCount = stats.failed

            // 更新状态文本
            if stats.total == 0 {
                newStatus.statusText = "No files to sync"
            } else if stats.pending > 0 {
                newStatus.statusText = "\(stats.pending) files waiting to sync"
            } else if stats.uploaded == stats.total {
                newStatus.statusText = "All files synced"
            } else {
                newStatus.statusText = "\(stats.uploaded)/\(stats.total) files synced"
            }

            self.syncStatus = newStatus
            print("CloudSync: [DEBUG] New status assigned - Uploaded: \(newStatus.uploadedCount), Pending: \(newStatus.pendingCount), Failed: \(newStatus.failedCount)")
            print("CloudSync: Status refreshed - Uploaded: \(stats.uploaded), Pending: \(stats.pending), Failed: \(stats.failed)")
        }
    }

    /// 获取文件详细信息（用于调试验证）
    func getFileDetails() -> String {
        let allFiles = scanLocalFiles()
        let onlineFiles = scanOnlineFiles()
        let offlineFiles = scanOfflineFiles()

        var details = """
        ========================================
        文件扫描详细信息
        ========================================

        """

        // 总览
        details += "总文件数: \(allFiles.count)\n"
        details += "在线测量文件: \(onlineFiles.count)\n"
        details += "离线测量文件: \(offlineFiles.count)\n\n"

        // 在线文件详情
        if onlineFiles.isEmpty {
            details += "📁 在线测量文件（MainSession_*.txt）: 无\n\n"
        } else {
            details += "📁 在线测量文件（MainSession_*.txt）:\n"
            for file in onlineFiles {
                let fileName = file.lastPathComponent
                let status = getFileUploadStatus(file)
                let fileSize = getFileSize(file)
                let statusEmoji = status == STATUS_UPLOADED ? "✅" : (status == STATUS_FAILED ? "❌" : "⏳")
                details += "  \(statusEmoji) \(fileName) (\(fileSize)) - \(status)\n"
            }
            details += "\n"
        }

        // 离线文件详情
        if offlineFiles.isEmpty {
            details += "📁 离线测量文件（BatchDownloads/*.bin）: 无\n\n"
        } else {
            details += "📁 离线测量文件（BatchDownloads/*.bin）:\n"
            for file in offlineFiles {
                let fileName = file.lastPathComponent
                let status = getFileUploadStatus(file)
                let fileSize = getFileSize(file)
                let statusEmoji = status == STATUS_UPLOADED ? "✅" : (status == STATUS_FAILED ? "❌" : "⏳")
                details += "  \(statusEmoji) \(fileName) (\(fileSize)) - \(status)\n"
            }
            details += "\n"
        }

        // 统计信息
        let stats = getFileStatistics()
        details += """
        ========================================
        同步状态统计
        ========================================
        已上传: \(stats.uploaded)
        待上传: \(stats.pending)
        上传失败: \(stats.failed)
        ========================================

        """

        return details
    }

    /// 获取文件大小（格式化输出）
    private func getFileSize(_ fileURL: URL) -> String {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let fileSize = attributes[.size] as? Int64 else {
            return "Unknown"
        }

        if fileSize < 1024 {
            return "\(fileSize) B"
        } else if fileSize < 1024 * 1024 {
            return String(format: "%.1f KB", Double(fileSize) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(fileSize) / (1024.0 * 1024.0))
        }
    }

    // MARK: - 文件上传（对齐Android line 213-299）

    /// 上传单个文件（带重试机制）
    func uploadFile(_ fileURL: URL,
                   deviceId: String,
                   userName: String?,
                   userDescription: String?,
                   retryCount: Int = 0,
                   completion: @escaping (Bool, String) -> Void) {

        guard isConfigValid() else {
            completion(false, "配置无效")
            return
        }

        guard let url = URL(string: "\(getApiBaseUrl())files/upload") else {
            completion(false, "服务器地址无效")
            return
        }

        guard let fileData = try? Data(contentsOf: fileURL) else {
            setFileUploadStatus(fileURL, status: STATUS_FAILED)
            completion(false, "文件读取失败")
            return
        }

        // 构建multipart请求（对齐Android line 226-242）
        var request = URLRequest(url: url, timeoutInterval: HTTP_TIMEOUT)
        request.httpMethod = "POST"

        let boundary = UUID().uuidString
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        // 添加认证头（对齐Android addAuthHeaders line 519-535）
        addAuthHeaders(to: &request)

        var body = Data()

        // 添加deviceId
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"deviceId\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(deviceId)\r\n".data(using: .utf8)!)

        // 添加userName（可选）
        if let userName = userName, !userName.isEmpty {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"userName\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(userName)\r\n".data(using: .utf8)!)
        }

        // 添加userDescription（可选）
        if let userDescription = userDescription, !userDescription.isEmpty {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"userDescription\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(userDescription)\r\n".data(using: .utf8)!)
        }

        // 添加文件
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n".data(using: .utf8)!)

        // 添加metadata（对齐Android line 238-241）
        // 使用相对路径以便跨平台兼容
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let relativePath = fileURL.path.replacingOccurrences(of: documentsPath.path + "/", with: "")

        let dateFormatter = ISO8601DateFormatter()
        let metadata: [String: Any] = [
            "originalPath": fileURL.path,  // 保留绝对路径用于本地追踪
            "relativePath": relativePath,   // 相对于Documents的路径，跨平台兼容
            "platform": "iOS",              // 平台标识
            "uploadTime": dateFormatter.string(from: Date())
        ]
        if let metadataJSON = try? JSONSerialization.data(withJSONObject: metadata),
           let metadataString = String(data: metadataJSON, encoding: .utf8) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"metadata\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(metadataString)\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        print("CloudSync: Uploading file: \(fileURL.lastPathComponent) to \(url)")

        // 发送请求
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("CloudSync: Upload failed for \(fileURL.lastPathComponent): \(error.localizedDescription)")

                    // 重试逻辑（对齐Android MAX_RETRY_COUNT）
                    if retryCount < (self?.MAX_RETRY_COUNT ?? 3) {
                        print("CloudSync: Retrying upload (\(retryCount + 1)/\(self?.MAX_RETRY_COUNT ?? 3))...")
                        DispatchQueue.main.asyncAfter(deadline: .now() + (self?.RETRY_DELAY ?? 5.0)) {
                            self?.uploadFile(fileURL,
                                           deviceId: deviceId,
                                           userName: userName,
                                           userDescription: userDescription,
                                           retryCount: retryCount + 1,
                                           completion: completion)
                        }
                    } else {
                        self?.setFileUploadStatus(fileURL, status: self?.STATUS_FAILED ?? "failed")
                        completion(false, "网络错误: \(error.localizedDescription)")
                    }
                    return
                }

                if let httpResponse = response as? HTTPURLResponse {
                    // HTTP 2xx 都是成功状态码（200 OK, 201 Created, 204 No Content等）
                    if httpResponse.statusCode >= 200 && httpResponse.statusCode < 300 {
                        print("CloudSync: Upload successful for \(fileURL.lastPathComponent) - HTTP \(httpResponse.statusCode)")
                        self?.setFileUploadStatus(fileURL, status: self?.STATUS_UPLOADED ?? "uploaded")
                        completion(true, "上传成功")
                    } else {
                        let errorMsg = "服务器错误: HTTP \(httpResponse.statusCode)"
                        print("CloudSync: Upload failed for \(fileURL.lastPathComponent) - \(errorMsg)")
                        self?.setFileUploadStatus(fileURL, status: self?.STATUS_FAILED ?? "failed")
                        completion(false, errorMsg)
                    }
                } else {
                    self?.setFileUploadStatus(fileURL, status: self?.STATUS_FAILED ?? "failed")
                    completion(false, "未知错误")
                }
            }
        }.resume()
    }

    // MARK: - 批量上传（对齐Android line 302-406）

    /// 上传离线测量文件
    func uploadOfflineFiles(userName: String?, userDescription: String?,
                           onProgress: UploadProgressCallback?,
                           onFileCompleted: FileCompletedCallback?,
                           onAllCompleted: AllCompletedCallback?) {
        uploadFilesFromList(scanOfflineFiles(),
                          category: "offline",
                          userName: userName,
                          userDescription: userDescription,
                          onProgress: onProgress,
                          onFileCompleted: onFileCompleted,
                          onAllCompleted: onAllCompleted)
    }

    /// 上传在线测量文件
    func uploadOnlineFiles(userName: String?, userDescription: String?,
                          onProgress: UploadProgressCallback?,
                          onFileCompleted: FileCompletedCallback?,
                          onAllCompleted: AllCompletedCallback?) {
        uploadFilesFromList(scanOnlineFiles(),
                          category: "online",
                          userName: userName,
                          userDescription: userDescription,
                          onProgress: onProgress,
                          onFileCompleted: onFileCompleted,
                          onAllCompleted: onAllCompleted)
    }

    /// 上传所有文件
    func uploadAllFiles(userName: String?, userDescription: String?,
                       onProgress: UploadProgressCallback?,
                       onFileCompleted: FileCompletedCallback?,
                       onAllCompleted: AllCompletedCallback?) {
        uploadFilesFromList(scanLocalFiles(),
                          category: "all",
                          userName: userName,
                          userDescription: userDescription,
                          onProgress: onProgress,
                          onFileCompleted: onFileCompleted,
                          onAllCompleted: onAllCompleted)
    }

    /// 通用批量上传方法（对齐Android uploadFilesFromList line 318-399）
    private func uploadFilesFromList(_ allFiles: [URL],
                                    category: String,
                                    userName: String?,
                                    userDescription: String?,
                                    onProgress: UploadProgressCallback?,
                                    onFileCompleted: FileCompletedCallback?,
                                    onAllCompleted: AllCompletedCallback?) {

        // 检查云端同步开关（对齐Android line 319）
        guard isCloudSyncEnabled() else {
            print("CloudSync: Cloud sync is disabled")
            onAllCompleted?(0, 0)
            return
        }

        guard isConfigValid() else {
            print("CloudSync: Config is invalid")
            onAllCompleted?(0, 0)
            return
        }

        // 筛选待上传文件
        let filesToUpload = allFiles.filter { !isFileUploaded($0) }

        guard !filesToUpload.isEmpty else {
            print("CloudSync: No \(category) files to upload")
            onAllCompleted?(0, 0)
            return
        }

        let deviceId = getDeviceId()
        print("CloudSync: Starting \(category) upload of \(filesToUpload.count) files with deviceId: \(deviceId)")

        var completed = 0
        var succeeded = 0
        var failed = 0
        let totalFiles = filesToUpload.count

        // 逐个上传文件
        for (index, fileURL) in filesToUpload.enumerated() {
            onProgress?(index + 1, totalFiles, fileURL.lastPathComponent)

            uploadFile(fileURL, deviceId: deviceId, userName: userName, userDescription: userDescription) { success, message in
                completed += 1
                if success {
                    succeeded += 1
                } else {
                    failed += 1
                }

                print("CloudSync: \(category) file \(completed)/\(totalFiles) completed: \(fileURL.lastPathComponent) - \(success ? "SUCCESS" : "FAILED")")
                onFileCompleted?(fileURL.lastPathComponent, success, message)

                // 检查是否全部完成
                if completed >= totalFiles {
                    print("CloudSync: \(category) upload completed: \(succeeded) succeeded, \(failed) failed")

                    // 更新最后同步时间（对齐Android）
                    if succeeded > 0 {
                        self.setLastSyncTime(Int64(Date().timeIntervalSince1970 * 1000))
                    }

                    onAllCompleted?(succeeded, failed)
                }
            }
        }
    }

    // MARK: - 云端连接测试（对齐Android line 450-499）
    func testCloudConnection(completion: @escaping (Result<String, Error>) -> Void) {
        guard isConfigValid() else {
            completion(.failure(NSError(domain: "CloudSync", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "配置无效"
            ])))
            return
        }

        // Health endpoint在服务器根目录，不在/api下
        var healthURL = getApiBaseUrl().replacingOccurrences(of: "/api", with: "")
        if !healthURL.hasSuffix("/") {
            healthURL += "/"
        }
        healthURL += "health"

        guard let url = URL(string: healthURL) else {
            completion(.failure(NSError(domain: "CloudSync", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "服务器地址无效"
            ])))
            return
        }

        var request = URLRequest(url: url, timeoutInterval: HTTP_TIMEOUT)
        request.httpMethod = "GET"

        // 添加认证头
        addAuthHeaders(to: &request)

        print("CloudSync: Testing connection to: \(healthURL)")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("CloudSync: Connection test failed: \(error.localizedDescription)")
                    completion(.failure(error))
                    return
                }

                if let httpResponse = response as? HTTPURLResponse,
                   httpResponse.statusCode == 200 {
                    print("CloudSync: Connection test successful")
                    completion(.success("连接成功"))
                } else if let httpResponse = response as? HTTPURLResponse {
                    print("CloudSync: Connection test failed - HTTP \(httpResponse.statusCode)")
                    completion(.failure(NSError(domain: "CloudSync", code: -3, userInfo: [
                        NSLocalizedDescriptionKey: "服务器错误: HTTP \(httpResponse.statusCode)"
                    ])))
                } else {
                    completion(.failure(NSError(domain: "CloudSync", code: -4, userInfo: [
                        NSLocalizedDescriptionKey: "未知错误"
                    ])))
                }
            }
        }.resume()
    }

    // MARK: - 基础配置管理（对齐Android CloudConfig line 42-120）

    /// 获取服务器地址（对齐Android line 45-47）
    func getServerUrl() -> String {
        return UserDefaults.standard.string(forKey: "serverUrl") ?? ""
    }

    /// 设置服务器地址（对齐Android line 52-54）
    func setServerUrl(_ url: String) {
        UserDefaults.standard.set(url, forKey: "serverUrl")
    }

    /// 获取API密钥（对齐Android line 59-61）
    func getApiKey() -> String {
        return UserDefaults.standard.string(forKey: "apiKey") ?? ""
    }

    /// 设置API密钥（对齐Android line 66-68）
    func setApiKey(_ key: String) {
        UserDefaults.standard.set(key, forKey: "apiKey")
    }

    /// 获取云端同步是否启用（对齐Android line 73-75）
    func isCloudSyncEnabled() -> Bool {
        return UserDefaults.standard.bool(forKey: "cloudSyncEnabled")
    }

    /// 设置云端同步启用状态（对齐Android line 80-82）
    func setCloudSyncEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "cloudSyncEnabled")
    }

    /// 获取设备ID（对齐Android CloudConfig line 101-113）
    func getDeviceId() -> String {
        if let deviceId = UserDefaults.standard.string(forKey: "deviceId"), !deviceId.isEmpty {
            return deviceId
        }

        // 对齐Android: 优先使用保存的MAC地址作为设备ID
        // Android从SharedPreferences的"mac_address"获取，iOS从UserDefaults的"mac_address"获取
        if let macAddress = UserDefaults.standard.string(forKey: "mac_address"), !macAddress.isEmpty {
            // 格式化：去掉冒号并转小写（对齐Android line 108）
            let formattedMac = macAddress.replacingOccurrences(of: ":", with: "").lowercased()
            setDeviceId(formattedMac)
            print("CloudSync: Using MAC address as deviceId: \(formattedMac)")
            return formattedMac
        }

        // 如果没有MAC地址，使用UUID作为后备方案（仅在未连接设备时）
        let newDeviceId = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        setDeviceId(newDeviceId)
        print("CloudSync: No MAC address found, using UUID as deviceId: \(newDeviceId)")
        return newDeviceId
    }

    /// 设置设备ID（对齐Android line 118-120）
    func setDeviceId(_ deviceId: String) {
        UserDefaults.standard.set(deviceId, forKey: "deviceId")
    }

    // MARK: - 高级配置方法（对齐Android CloudConfig）

    /// 获取最后同步时间（对齐Android line 87-89）
    func getLastSyncTime() -> Int64 {
        return UserDefaults.standard.object(forKey: "lastSyncTime") as? Int64 ?? 0
    }

    /// 设置最后同步时间（对齐Android line 94-96）
    func setLastSyncTime(_ timestamp: Int64) {
        UserDefaults.standard.set(timestamp, forKey: "lastSyncTime")
    }

    /// 验证配置是否有效（对齐Android line 125-129）
    func isConfigValid() -> Bool {
        let url = serverURL.trimmingCharacters(in: .whitespaces)
        return !url.isEmpty && (url.hasPrefix("http://") || url.hasPrefix("https://"))
    }

    /// 获取完整的API基础URL（对齐Android line 134-140）
    func getApiBaseUrl() -> String {
        let url = serverURL
        if url.hasSuffix("/") {
            return url
        }
        return url + "/"
    }

    /// 获取用户显示名称（对齐Android line 234-244）
    func getUserDisplayName() -> String {
        if let username = currentUser?.username, !username.isEmpty {
            return username
        }
        if let email = currentUser?.email, !email.isEmpty {
            return email.components(separatedBy: "@").first ?? "用户"
        }
        return "用户"
    }

    /// 获取配置摘要信息（对齐Android line 152-159）
    func getConfigSummary() -> String {
        return "Server: \(serverURL), Enabled: \(isCloudSyncEnabled()), HasApiKey: \(!apiKey.isEmpty), DeviceId: \(getDeviceId()), LoggedIn: \(isLoggedIn)"
    }

    /// 清除所有云端配置（对齐Android line 145-147）
    func clearAllSettings() {
        UserDefaults.standard.removeObject(forKey: "serverUrl")
        UserDefaults.standard.removeObject(forKey: "apiKey")
        UserDefaults.standard.removeObject(forKey: "cloudSyncEnabled")
        UserDefaults.standard.removeObject(forKey: "lastSyncTime")
        UserDefaults.standard.removeObject(forKey: "deviceId")
        logout()  // 同时清除登录信息
        print("CloudSync: All settings cleared")
    }

    // MARK: - 工具方法

    /// 清除所有上传状态（对齐Android line 511-514）
    func clearAllUploadStatus() {
        let allFiles = scanLocalFiles()
        for file in allFiles {
            let key = "upload_status_\(file.path)"
            uploadStatusStore.removeObject(forKey: key)
        }
        print("CloudSync: All upload status cleared")
    }

    /// 测试云端连接（对齐Android line 451-499）
    func testConnection(completion: @escaping (Bool, String) -> Void) {
        // 验证配置是否有效
        guard !serverURL.isEmpty else {
            completion(false, "请先配置服务器地址")
            return
        }

        guard serverURL.hasPrefix("http://") || serverURL.hasPrefix("https://") else {
            completion(false, "服务器地址格式无效，必须以http://或https://开头")
            return
        }

        // Health endpoint在服务器根路径，不在/api下（对齐Android line 460）
        var baseServerUrl = serverURL
        if baseServerUrl.hasSuffix("/api") {
            baseServerUrl = String(baseServerUrl.dropLast(4))
        }
        if baseServerUrl.hasSuffix("/") {
            baseServerUrl = String(baseServerUrl.dropLast())
        }
        let healthUrl = baseServerUrl + "/health"

        guard let url = URL(string: healthUrl) else {
            completion(false, "无效的URL: \(healthUrl)")
            return
        }

        var request = URLRequest(url: url, timeoutInterval: HTTP_TIMEOUT)
        request.httpMethod = "GET"

        // 添加认证头（对齐Android line 465）
        addAuthHeaders(to: &request)

        print("CloudSync: Testing connection to: \(healthUrl)")

        // 发送网络请求（对齐Android line 471-498）
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                let errorMsg = "连接失败: \(error.localizedDescription)"
                print("CloudSync: Connection test failed: \(error)")
                DispatchQueue.main.async {
                    completion(false, errorMsg)
                }
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                DispatchQueue.main.async {
                    completion(false, "无效的响应")
                }
                return
            }

            if httpResponse.statusCode >= 200 && httpResponse.statusCode < 300 {
                print("CloudSync: Connection test successful")
                DispatchQueue.main.async {
                    completion(true, "连接成功")
                }
            } else {
                let errorMsg = "服务器错误: HTTP \(httpResponse.statusCode)"
                print("CloudSync: Connection test failed - \(errorMsg)")
                DispatchQueue.main.async {
                    completion(false, errorMsg)
                }
            }
        }.resume()
    }

    /// 添加认证头（对齐Android addAuthHeaders line 518-535）
    private func addAuthHeaders(to request: inout URLRequest) {
        // 优先使用JWT Token认证
        if let authToken = authToken, !authToken.isEmpty {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
            print("CloudSync: Added JWT Authorization header")
            return
        }

        // 向下兼容：如果没有JWT Token，使用API Key
        if !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
            print("CloudSync: Added X-API-Key header (fallback)")
        }
        // 如果都没有配置，将以匿名方式访问（如果服务器支持的话）
    }


    // MARK: - 同步状态管理（保留现有功能）
    func updateSyncStatus(uploaded: Int? = nil, pending: Int? = nil, failed: Int? = nil, text: String? = nil) {
        var newStatus = syncStatus

        if let uploaded = uploaded {
            newStatus.uploadedCount = uploaded
        }
        if let pending = pending {
            newStatus.pendingCount = pending
        }
        if let failed = failed {
            newStatus.failedCount = failed
        }
        if let text = text {
            newStatus.statusText = text
        }

        syncStatus = newStatus
    }

    func startUpload(totalFiles: Int) {
        var newStatus = syncStatus
        newStatus.isUploading = true
        newStatus.uploadProgress = 0.0
        newStatus.statusText = "开始上传 \(totalFiles) 个文件..."
        syncStatus = newStatus
    }

    func updateUploadProgress(_ progress: Double) {
        var newStatus = syncStatus
        newStatus.uploadProgress = progress
        syncStatus = newStatus
    }

    func finishUpload(success: Bool) {
        var newStatus = syncStatus
        newStatus.isUploading = false
        newStatus.uploadProgress = success ? 1.0 : 0.0
        newStatus.statusText = success ? "上传完成" : "上传失败"
        syncStatus = newStatus
    }

    // MARK: - Private Methods
    private func saveUserInfo(_ userInfo: UserInfo) {
        if let token = userInfo.token {
            _ = KeychainHelper.shared.save(token, forKey: "authToken")
        }
        UserDefaults.standard.set(userInfo.email, forKey: "userEmail")
        UserDefaults.standard.set(userInfo.userId, forKey: "userId")
        if let username = userInfo.username {
            UserDefaults.standard.set(username, forKey: "username")
        }
        UserDefaults.standard.set(true, forKey: "isLoggedIn")

        isLoggedIn = true
        currentUser = userInfo
    }

    private func checkLoginStatus() {
        isLoggedIn = UserDefaults.standard.bool(forKey: "isLoggedIn")
        if isLoggedIn {
            currentUser = UserInfo(
                userId: UserDefaults.standard.string(forKey: "userId"),
                email: UserDefaults.standard.string(forKey: "userEmail"),
                username: UserDefaults.standard.string(forKey: "username"),
                role: nil,
                token: KeychainHelper.shared.get("authToken"),
                userName: UserDefaults.standard.string(forKey: "username") ?? "",
                userDescription: ""
            )
        }
    }
}

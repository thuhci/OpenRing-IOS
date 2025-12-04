//
//  DashboardView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_main.xml - Dashboard部分
//

import SwiftUI

struct DashboardView: View {
    @ObservedObject var viewModel: MainTabViewModel
    @State private var showSettings = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 扫描和连接卡片
                ScanConnectCard(viewModel: viewModel, showSettings: $showSettings)

                // 时间管理卡片
                TimeManagementCard(viewModel: viewModel)

                // 云端同步状态卡片
                CloudSyncCard(viewModel: viewModel)

                // 用户信息表单
                UserInfoCard(viewModel: viewModel)
            }
            .padding(16)
            .padding(.top, 8) // 额外顶部边距，避免被灵动岛遮挡
        }
        .onTapGesture {
            // ✅ 点击空白区域收起键盘
            hideKeyboard()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $viewModel.showLoginView) {
            LoginView(onLoginSuccess: {
                viewModel.showLoginView = false
            })
        }
        // ✅ 对齐Android Toast：显示操作反馈alert
        .alert(isPresented: $viewModel.showAlert) {
            Alert(
                title: Text(viewModel.alertTitle),
                message: Text(viewModel.alertMessage),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

// MARK: - Scan & Connect Card
struct ScanConnectCard: View {
    @ObservedObject var viewModel: MainTabViewModel
    @Binding var showSettings: Bool

    var body: some View {
        CardContainer {
            HStack(spacing: 0) {
                // 扫描按钮
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24))
                        .foregroundColor(Color.primary)

                    Button(action: {
                        showSettings = true
                    }) {
                        Text("Scan Ring")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.primary)
                            .cornerRadius(6)
                    }

                    Text("Find devices")
                        .font(.system(size: 10))
                        .foregroundColor(Color.textSecondary)
                }
                .frame(maxWidth: .infinity)

                // 连接按钮
                VStack(spacing: 8) {
                    let isConnected = viewModel.deviceInfo?.connectionStatus == .connected

                    Image(systemName: isConnected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                        .font(.system(size: 24))
                        .foregroundColor(isConnected ? Color.statusConnected : Color.textSecondary)

                    Button(action: {
                        if isConnected {
                            viewModel.disconnectDevice()
                        } else {
                            viewModel.connectToDevice()
                        }
                    }) {
                        Text(isConnected ? "Connected" : "Connect")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(isConnected ? Color.statusConnected : Color.textSecondary)
                            .cornerRadius(6)
                    }

                    Text(viewModel.deviceInfo?.ringId ?? "No Device")
                        .font(.system(size: 10))
                        .foregroundColor(isConnected ? Color.statusConnected : Color.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(16)
        }
    }
}

// MARK: - Time Management Card
struct TimeManagementCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 20))
                        .foregroundColor(Color.primary)

                    Text("Time Management")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color.textPrimary)
                }

                HStack(spacing: 16) {
                    Button(action: {
                        viewModel.updateTime()
                    }) {
                        Text("Update Time")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .cornerRadius(6)
                    }

                    Button(action: {
                        viewModel.calibrate()
                    }) {
                        Text("Calibrate")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.statusConnected)
                            .cornerRadius(6)
                    }
                }
            }
            .padding(16)
        }
    }
}

// MARK: - Cloud Sync Card
struct CloudSyncCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                // 标题和状态指示
                HStack {
                    Text("☁️ Cloud Sync Status")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color.textPrimary)

                    Spacer()

                    Text(viewModel.cloudSyncStatus.isEnabled ? "Enabled" : "Disabled")
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(viewModel.cloudSyncStatus.isEnabled ?
                                  Color.statusConnected : Color.statusDisconnected)
                        .cornerRadius(4)
                }

                // 同步统计信息
                HStack(spacing: 0) {
                    VStack(spacing: 4) {
                        Text("\(viewModel.cloudSyncStatus.uploadedCount)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Color.statusConnected)

                        Text("Uploaded")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 4) {
                        Text("\(viewModel.cloudSyncStatus.pendingCount)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Color.orange)

                        Text("Pending")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 4) {
                        Text("\(viewModel.cloudSyncStatus.failedCount)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Color.red)

                        Text("Failed")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 8)

                // 同步状态文本
                Text(viewModel.cloudSyncStatus.statusText)
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.background)
                    .cornerRadius(4)

                // 上传进度条
                if viewModel.cloudSyncStatus.isUploading {
                    ProgressView(value: viewModel.cloudSyncStatus.uploadProgress)
                        .progressViewStyle(LinearProgressViewStyle())
                }

                // 操作按钮
                HStack(spacing: 16) {
                    Button(action: {
                        viewModel.manualSync()
                    }) {
                        Text("Manual Sync")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .cornerRadius(6)
                    }
                    .disabled(!viewModel.cloudSyncStatus.isEnabled)

                    Button(action: {
                        viewModel.viewCloudData()
                    }) {
                        Text("View Cloud Data")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.statusConnected)
                            .cornerRadius(6)
                    }
                    .disabled(!viewModel.cloudSyncStatus.isEnabled)
                }
            }
            .padding(16)
        }
    }
}

// MARK: - User Info Card
struct UserInfoCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("👤 User Information")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                VStack(spacing: 8) {
                    TextField("User Name (Required)", text: $viewModel.userInfo.userName)
                        .textFieldStyle(CustomTextFieldStyle())

                    TextField("Description (Optional)", text: $viewModel.userInfo.userDescription)
                        .textFieldStyle(CustomTextFieldStyle())
                }

                Button(action: {
                    viewModel.saveUserInfo()
                }) {
                    Text("Save User Info")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.primary)
                        .cornerRadius(6)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(16)
        }
    }
}

// MARK: - Card Container
struct CardContainer<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .background(Color.white)
            .cornerRadius(8)
            .shadow(color: Color.black.opacity(0.1), radius: 2, x: 0, y: 1)
    }
}

#Preview {
    DashboardView(viewModel: MainTabViewModel())
}

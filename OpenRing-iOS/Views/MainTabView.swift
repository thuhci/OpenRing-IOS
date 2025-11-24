//
//  MainTabView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_main.xml
//

import SwiftUI

struct MainTabView: View {
    @StateObject private var viewModel = MainTabViewModel()
    @State private var selectedTab = 0

    var body: some View {
        VStack(spacing: 0) {
            // 顶部状态栏
            HeaderView(deviceInfo: $viewModel.deviceInfo)

            // 主内容区域
            TabView(selection: $selectedTab) {
                DashboardView(viewModel: viewModel)
                    .tag(0)

                OnlineView(viewModel: viewModel)
                    .tag(1)

                OfflineView(viewModel: viewModel)
                    .tag(2)

                LogsView(viewModel: viewModel)
                    .tag(3)
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))

            // 底部导航栏
            BottomNavigationView(selectedTab: $selectedTab)
        }
        .background(Color.background)
    }
}

// MARK: - Header View
struct HeaderView: View {
    @Binding var deviceInfo: DeviceInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 标题和连接状态
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("T-Ring Monitor")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)

                    Text("Professional Health Tracking")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.9))
                }

                Spacer()

                // 连接状态
                if let device = deviceInfo {
                    Text(device.connectionStatus.rawValue)
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            device.connectionStatus == .connected ?
                            Color.statusConnected : Color.statusDisconnected
                        )
                        .cornerRadius(6)
                } else {
                    Text("Not Connected")
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.statusDisconnected)
                        .cornerRadius(6)
                }
            }

            // 设备信息
            if let device = deviceInfo {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ring ID: \(device.ringId)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white)

                        Text("MAC: \(device.macAddress) | Version: \(device.version)")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    }

                    Spacer()

                    Text("\(device.batteryLevel)%")
                        .font(.system(size: 11))
                        .foregroundColor(.white)
                }
            } else {
                Text("No device selected. Go to Settings to connect.")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [Color.primary, Color.primary.opacity(0.8)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

// MARK: - Bottom Navigation View
struct BottomNavigationView: View {
    @Binding var selectedTab: Int

    var body: some View {
        HStack(spacing: 0) {
            NavigationButton(
                icon: "chart.bar.fill",
                title: "Dashboard",
                isSelected: selectedTab == 0
            ) {
                selectedTab = 0
            }

            NavigationButton(
                icon: "waveform.path.ecg",
                title: "Online",
                isSelected: selectedTab == 1
            ) {
                selectedTab = 1
            }

            NavigationButton(
                icon: "arrow.down.circle.fill",
                title: "Offline",
                isSelected: selectedTab == 2
            ) {
                selectedTab = 2
            }

            NavigationButton(
                icon: "doc.text.fill",
                title: "Logs",
                isSelected: selectedTab == 3
            ) {
                selectedTab = 3
            }
        }
        .frame(height: 60)
        .background(Color.white)
        .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: -2)
    }
}

struct NavigationButton: View {
    let icon: String
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 24))

                Text(title)
                    .font(.system(size: 10))
            }
            .frame(maxWidth: .infinity)
            .foregroundColor(isSelected ? Color.primary : Color.textSecondary)
        }
    }
}

#Preview {
    MainTabView()
}

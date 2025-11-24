//
//  LogsView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_main.xml - Logs部分
//

import SwiftUI

struct LogsView: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 标题
                HStack(spacing: 8) {
                    Image(systemName: "doc.text.fill")
                        .font(.system(size: 20))
                        .foregroundColor(Color.primary)

                    Text("System Logs")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Color.textPrimary)

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // 日志记录控制卡片
                LogRecordingControlCard(viewModel: viewModel)

                // 日志显示卡片
                LogDisplayCard(viewModel: viewModel)
            }
            .padding(.bottom, 16)
        }
    }
}

// MARK: - Log Recording Control Card
struct LogRecordingControlCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Log Recording Control")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                Text("Ready")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)

                HStack(spacing: 16) {
                    Button(action: {
                        viewModel.startLogRecording()
                    }) {
                        Text("Start Recording")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .background(Color.statusConnected)
                            .cornerRadius(6)
                    }

                    Button(action: {
                        viewModel.stopLogRecording()
                    }) {
                        Text("Stop Recording")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .background(Color.textSecondary)
                            .cornerRadius(6)
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Log Display Card
struct LogDisplayCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Real-time Log Display")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                ScrollView {
                    Text(viewModel.logs)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineSpacing(4)
                }
                .frame(height: 300)
                .padding(12)
                .background(Color.background)
                .cornerRadius(4)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

#Preview {
    LogsView(viewModel: MainTabViewModel())
}

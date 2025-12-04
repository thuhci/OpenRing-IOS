//
//  OfflineView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_main.xml - Offline部分
//

import SwiftUI

struct OfflineView: View {
    @ObservedObject var viewModel: MainTabViewModel
    @State private var totalDuration = "300"
    @State private var segmentDuration = "60"

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 标题
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(Color.primary)

                    Text("Offline Download")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Color.textPrimary)

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // 运动控制卡片
                ExerciseControlCard(
                    viewModel: viewModel,
                    totalDuration: $totalDuration,
                    segmentDuration: $segmentDuration
                )

                // 文件列表卡片
                FileListCard(viewModel: viewModel)
            }
            .padding(.bottom, 16)
        }
        .onTapGesture {
            // ✅ 点击空白区域收起键盘
            hideKeyboard()
        }
    }
}

// MARK: - Exercise Control Card
struct ExerciseControlCard: View {
    @ObservedObject var viewModel: MainTabViewModel
    @Binding var totalDuration: String
    @Binding var segmentDuration: String

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Exercise Control")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Total Exercise Duration (seconds)")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)

                    TextField("300", text: $totalDuration)
                        .keyboardType(.numberPad)
                        .textFieldStyle(CustomTextFieldStyle())
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Exercise Segment Duration (seconds)")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)

                    TextField("60", text: $segmentDuration)
                        .keyboardType(.numberPad)
                        .textFieldStyle(CustomTextFieldStyle())
                }

                // 动态状态显示（对齐Android exerciseStatusText）
                HStack {
                    Text("Status:")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)

                    Text(viewModel.exerciseStatus)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(getExerciseStatusColor())
                }

                HStack(spacing: 16) {
                    Button(action: {
                        if let total = Int(totalDuration),
                           let segment = Int(segmentDuration) {
                            viewModel.startExercise(totalDuration: total, segmentDuration: segment)
                        }
                    }) {
                        Text("Start Exercise")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.statusConnected)
                            .cornerRadius(6)
                    }

                    Button(action: {
                        viewModel.stopExercise()
                    }) {
                        Text("Stop Exercise")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.textSecondary)
                            .cornerRadius(6)
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
        .alert(isPresented: $viewModel.showExerciseCompleteAlert) {
            Alert(
                title: Text("Exercise Complete"),
                message: Text("The exercise test has been completed successfully."),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    // 根据状态文本返回不同的颜色（对齐测量状态颜色）
    private func getExerciseStatusColor() -> Color {
        if viewModel.exerciseStatus.contains("Exercise: Segment") || viewModel.exerciseStatus.contains("starting") {
            return Color.statusConnected  // 运动中显示绿色
        } else if viewModel.exerciseStatus.contains("completed") {
            return Color.blue  // 完成显示蓝色
        } else if viewModel.exerciseStatus.contains("Failed") || viewModel.exerciseStatus.contains("stopped") {
            return Color.red  // 失败或停止显示红色
        } else {
            return Color.textSecondary  // 默认灰色
        }
    }
}

// MARK: - File List Card
struct FileListCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                // 标题和统计
                HStack {
                    Text("File List")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color.textPrimary)

                    Spacer()

                    Text("\(viewModel.files.count) files, \(selectedCount) selected")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                }

                // 获取文件列表按钮
                Button(action: {
                    viewModel.getFileList()
                }) {
                    Text("Get File List")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.statusConnected)
                        .cornerRadius(6)
                }

                // 格式化文件系统按钮
                Button(action: {
                    viewModel.formatFileSystem()
                }) {
                    Text("Format File System")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.orange)
                        .cornerRadius(6)
                }

                // 文件列表
                if viewModel.files.isEmpty {
                    VStack(spacing: 8) {
                        Text("No files")
                            .font(.system(size: 14))
                            .foregroundColor(Color.textSecondary)

                        Text("Click 'Get File List' to fetch files")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .background(Color.background)
                    .cornerRadius(4)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(viewModel.files) { file in
                                FileRow(file: file) {
                                    toggleFileSelection(file)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                    .padding(8)
                    .background(Color.background)
                    .cornerRadius(4)
                }

                // 下载进度显示（对齐Android进度条）
                if viewModel.isDownloading {
                    VStack(spacing: 8) {
                        Text("下载中...")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        ProgressView(value: viewModel.downloadProgress)
                            .progressViewStyle(LinearProgressViewStyle())

                        Text("\(Int(viewModel.downloadProgress * 100))%")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.textPrimary)
                    }
                    .padding(.vertical, 8)
                }

                // 下载按钮
                Button(action: {
                    viewModel.downloadSelected()
                }) {
                    Text("Download Selected (\(selectedCount))")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 100)
                        .background(viewModel.isDownloading ? Color.gray : Color.orange)
                        .cornerRadius(6)
                }
                .disabled(viewModel.isDownloading)

                Button(action: {
                    viewModel.downloadAll()
                }) {
                    Text("Download All")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 100)
                        .background(viewModel.isDownloading ? Color.gray : Color.orange)
                        .cornerRadius(6)
                }
                .disabled(viewModel.isDownloading)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private var selectedCount: Int {
        viewModel.files.filter { $0.isSelected }.count
    }

    private func toggleFileSelection(_ file: FileInfo) {
        if let index = viewModel.files.firstIndex(where: { $0.id == file.id }) {
            viewModel.files[index].isSelected.toggle()
        }
    }
}

// MARK: - File Row
struct FileRow: View {
    let file: FileInfo
    let onToggle: () -> Void

    var body: some View {
        HStack {
            Button(action: onToggle) {
                Image(systemName: file.isSelected ? "checkmark.square.fill" : "square")
                    .foregroundColor(file.isSelected ? Color.primary : Color.textSecondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(file.fileName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.textPrimary)

                Text("\(file.fileTypeDescription) • \(file.formattedSize)")
                    .font(.system(size: 10))
                    .foregroundColor(Color.textSecondary)

                Text("时间: \(file.timestamp)")
                    .font(.system(size: 10))
                    .foregroundColor(Color.textSecondary)

                Text("状态: \(file.uploadStatus.rawValue)")
                    .font(.system(size: 10))
                    .foregroundColor(file.uploadStatus == .uploaded ? Color.statusConnected : Color.textSecondary)
            }

            Spacer()
        }
        .padding(8)
        .background(Color.white)
        .cornerRadius(4)
    }

}

#Preview {
    OfflineView(viewModel: MainTabViewModel())
}

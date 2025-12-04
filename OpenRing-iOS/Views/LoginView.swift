//
//  LoginView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_login.xml
//

import SwiftUI
import Combine

struct LoginView: View {
    @StateObject private var viewModel = LoginViewModel()
    var onLoginSuccess: (() -> Void)?  // 登录成功回调（对齐Android）

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Logo区域
                VStack(spacing: 8) {
                    Image(systemName: "circle.hexagonpath.fill")
                        .resizable()
                        .frame(width: 64, height: 64)
                        .foregroundColor(.primary)

                    Text("OpenRing Cloud")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(Color.textPrimary)

                    Text("智能戒指云端同步服务")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)
                }
                .padding(.bottom, 32)

                // 登录表单卡片
                VStack(alignment: .leading, spacing: 0) {
                    // 标题
                    Text(viewModel.isRegisterMode ? "注册账户" : "登录账户")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, 24)

                    // 邮箱输入
                    VStack(alignment: .leading, spacing: 8) {
                        Text("邮箱地址")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        TextField("请输入邮箱地址", text: $viewModel.email)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .textFieldStyle(CustomTextFieldStyle())
                    }
                    .padding(.bottom, 16)

                    // 用户名输入（注册时显示）
                    if viewModel.isRegisterMode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("用户名（可选）")
                                .font(.system(size: 12))
                                .foregroundColor(Color.textSecondary)

                            TextField("请输入用户名", text: $viewModel.username)
                                .autocapitalization(.none)
                                .textFieldStyle(CustomTextFieldStyle())
                        }
                        .padding(.bottom, 16)
                    }

                    // 密码输入
                    VStack(alignment: .leading, spacing: 8) {
                        Text("密码")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        SecureField("请输入密码", text: $viewModel.password)
                            .textFieldStyle(CustomTextFieldStyle())
                    }
                    .padding(.bottom, 16)

                    // 确认密码输入（注册时显示）
                    if viewModel.isRegisterMode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("确认密码")
                                .font(.system(size: 12))
                                .foregroundColor(Color.textSecondary)

                            SecureField("请再次输入密码", text: $viewModel.passwordConfirm)
                                .textFieldStyle(CustomTextFieldStyle())
                        }
                        .padding(.bottom, 24)
                    } else {
                        Spacer().frame(height: 8)
                    }

                    // 进度条
                    if viewModel.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.bottom, 16)
                    }

                    // 错误提示
                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.bottom, 16)
                    }

                    // 登录/注册按钮
                    Button(action: {
                        viewModel.performAction(onSuccess: {
                            onLoginSuccess?()
                        })
                    }) {
                        Text(viewModel.isRegisterMode ? "注册" : "登录")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Color.primary)
                            .cornerRadius(8)
                    }
                    .disabled(viewModel.isLoading)
                    .padding(.bottom, 16)

                    // 切换模式
                    HStack(spacing: 4) {
                        Text(viewModel.isRegisterMode ? "已有账户？" : "还没有账户？")
                            .font(.system(size: 14))
                            .foregroundColor(Color.textSecondary)

                        Button(action: {
                            viewModel.toggleMode()
                        }) {
                            Text(viewModel.isRegisterMode ? "立即登录" : "立即注册")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color.blue)
                        }
                        .disabled(viewModel.isLoading)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(24)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.1), radius: 8, x: 0, y: 2)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)

                // 提示信息
                Text("请确保在设置中已配置服务器地址")
                    .font(.system(size: 12))
                    .foregroundColor(Color.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
            }
            .padding(.vertical, 24)
        }
        .onTapGesture {
            // ✅ 点击空白区域收起键盘
            hideKeyboard()
        }
        .background(Color.background)
    }
}

// MARK: - ViewModel
class LoginViewModel: ObservableObject {
    @Published var email = ""
    @Published var username = ""
    @Published var password = ""
    @Published var passwordConfirm = ""
    @Published var isRegisterMode = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    func toggleMode() {
        isRegisterMode.toggle()
        clearInputs()
        errorMessage = nil
    }

    func clearInputs() {
        email = ""
        username = ""
        password = ""
        passwordConfirm = ""
    }

    func performAction(onSuccess: @escaping () -> Void) {
        errorMessage = nil

        // 输入验证（对齐Android LoginActivity line 209-367）
        guard !email.isEmpty else {
            errorMessage = "请输入邮箱地址"
            return
        }

        guard isValidEmail(email) else {
            errorMessage = "请输入有效的邮箱地址"
            return
        }

        guard !password.isEmpty else {
            errorMessage = "请输入密码"
            return
        }

        if isRegisterMode {
            guard password.count >= 6 else {
                errorMessage = "密码至少需要6位字符"
                return
            }

            guard password == passwordConfirm else {
                errorMessage = "两次输入的密码不一致"
                return
            }
        }

        // 调用CloudSyncService真实API
        isLoading = true

        if isRegisterMode {
            // 注册（对齐Android line 287-365）
            CloudSyncService.shared.register(email: email, password: password, username: username.isEmpty ? nil : username) { [weak self] result in
                self?.isLoading = false
                switch result {
                case .success:
                    onSuccess()
                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        } else {
            // 登录（对齐Android line 209-285）
            CloudSyncService.shared.login(email: email, password: password) { [weak self] result in
                self?.isLoading = false
                switch result {
                case .success:
                    onSuccess()
                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func isValidEmail(_ email: String) -> Bool {
        let emailRegex = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        let emailPredicate = NSPredicate(format:"SELF MATCHES %@", emailRegex)
        return emailPredicate.evaluate(with: email)
    }
}

// MARK: - Custom TextField Style
struct CustomTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(12)
            .background(Color(UIColor.systemGray6))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(UIColor.systemGray4), lineWidth: 1)
            )
    }
}

#Preview {
    LoginView(onLoginSuccess: {
        print("登录成功")
    })
}

//
//  View+Keyboard.swift
//  OpenRing-iOS
//
//  键盘相关的 View 扩展
//

import SwiftUI

// MARK: - 键盘收起扩展
extension View {
    /// 隐藏键盘
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// 添加点击收起键盘的手势修饰符
    func dismissKeyboardOnTap() -> some View {
        self.onTapGesture {
            hideKeyboard()
        }
    }
}

//
//  OpenRing_iOSApp.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android OpenRing项目
//

import SwiftUI

@main
struct OpenRing_iOSApp: App {
    var body: some Scene {
        WindowGroup {
            // 直接启动主界面，和Android一致
            MainTabView()
        }
    }
}

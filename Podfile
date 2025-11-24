require 'fileutils'
platform :ios, '15.0'
use_frameworks! :linkage => :static

# 避免 ~/Library/Caches 无权限，强制使用项目本地缓存目录
cache_root = File.expand_path('.cocoapods_cache', __dir__)
FileUtils.mkdir_p(cache_root)
Pod::Config.instance.cache_root = Pathname.new(cache_root)

target 'OpenRing-iOS' do
  # BCLRingSDK 依赖（使用静态链接避免符号冲突）
  # 这些模块需要提供给编译器，但会被静态链接以避免运行时重复加载
  pod 'Foil', '~> 5.1.2'
  pod 'iOSDFULibrary'
  pod 'RxSwift', '~> 6.9.0'
  pod 'RxCocoa', '~> 6.9.0'
  pod 'SwiftDate'
  pod 'SwiftyBeaver', '1.9.5'
  pod 'Zip'

  # PyTorch Mobile for AI inference
  # 使用完整版而非Lite版，以支持标准TorchScript模型
  pod 'LibTorch', '~> 2.1.0'

  # Charts for real-time data visualization
  pod 'DGCharts', '~> 5.1.0'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      # Enable C++17 for all pods (required for LibTorch-Lite)
      config.build_settings['CLANG_CXX_LANGUAGE_STANDARD'] = 'gnu++17'

      # Ensure iOS deployment target is consistent
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end

  # Override the C++ standard in the xcconfig files
  installer.generated_aggregate_targets.each do |aggregate_target|
    aggregate_target.xcconfigs.each do |config_name, config_file|
      xcconfig_path = aggregate_target.xcconfig_path(config_name)
      config_file.save_as(xcconfig_path)

      # Read and modify the xcconfig file
      File.open(xcconfig_path, 'r+') do |file|
        content = file.read
        # Replace c++14 with gnu++17
        content.gsub!(/CLANG_CXX_LANGUAGE_STANDARD = c\+\+14/, 'CLANG_CXX_LANGUAGE_STANDARD = gnu++17')

        # 关键修复：移除 BCLRingSDK 已包含的框架链接（避免符号冲突）
        if aggregate_target.name == 'Pods-OpenRing-iOS'
          content.gsub!(/-framework "Foil"\s*/, '')
          content.gsub!(/-framework "NordicDFU"\s*/, '')
          content.gsub!(/-framework "RxCocoa"\s*/, '')
          content.gsub!(/-framework "RxRelay"\s*/, '')
          content.gsub!(/-framework "RxSwift"\s*/, '')
          content.gsub!(/-framework "SwiftDate"\s*/, '')
          content.gsub!(/-framework "SwiftyBeaver"\s*/, '')
          content.gsub!(/-framework "ZIPFoundation"\s*/, '')
          content.gsub!(/-framework "Zip"\s*/, '')
          puts "✅ [#{config_name}] 已移除与 BCLRingSDK 冲突的框架链接"
        end

        file.rewind
        file.write(content)
        file.truncate(file.pos)
      end
    end
  end
end

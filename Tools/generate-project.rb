#!/usr/bin/env ruby
# Copyright (c) 2026 Sinan Karasu
# SPDX-License-Identifier: MIT
require 'xcodeproj'
root = File.expand_path('..', __dir__)
project = Xcodeproj::Project.new(File.join(root, 'PitchLab.xcodeproj'))
target = project.new_target(:application, 'PitchLab', :osx, '15.0')
group = project.main_group.new_group('App', 'App')
Dir.glob(File.join(root, 'App', '*.swift')).sort.each do |path|
  target.source_build_phase.add_file_reference(group.new_file(File.basename(path)))
end
info = group.new_file('Info.plist')
package = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = '.'
project.root_object.package_references << package
product = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
product.product_name = 'PitchLabCore'
target.package_product_dependencies << product
build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
build_file.product_ref = product
target.frameworks_build_phase.files << build_file
project.build_configurations.each do |config|
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['MACOSX_DEPLOYMENT_TARGET'] = '15.0'
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
end
target.build_configurations.each do |config|
  s = config.build_settings
  s['SDKROOT'] = 'auto'
  s['SUPPORTED_PLATFORMS'] = 'macosx iphoneos iphonesimulator'
  s['SUPPORTS_MACCATALYST'] = 'NO'
  s['TARGETED_DEVICE_FAMILY'] = '2'
  s['MACOSX_DEPLOYMENT_TARGET'] = '15.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'org.bozuk.sinan.PitchLab'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['SWIFT_VERSION'] = '5.0'
  s['SWIFT_STRICT_CONCURRENCY'] = 'complete'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ENV.fetch('DEVELOPMENT_TEAM', '')
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_FILE'] = 'App/Info.plist'
  s['INFOPLIST_KEY_CFBundleDisplayName'] = 'PitchLab'
  s['INFOPLIST_KEY_LSApplicationCategoryType'] = 'public.app-category.music'
  s['INFOPLIST_KEY_UIApplicationSceneManifest_Generation'] = 'YES'
  s['INFOPLIST_KEY_UILaunchScreen_Generation'] = 'YES'
  s['INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad'] = 'UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight'
  s['ENABLE_APP_SANDBOX'] = 'YES'
  s['ENABLE_USER_SELECTED_FILES'] = 'readwrite'
  s['ENABLE_HARDENED_RUNTIME'] = 'YES'
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['MARKETING_VERSION'] = '0.1.0'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/../Frameworks']
  s['LD_RUNPATH_SEARCH_PATHS[sdk=iphone*]'] = ['$(inherited)', '@executable_path/Frameworks']
  s['SWIFT_EMIT_LOC_STRINGS'] = 'YES'
end
# Cocoa is added by new_target(:osx); SwiftUI links the platform frameworks.
target.frameworks_build_phase.files.to_a.each do |file|
  file.remove_from_project if file.file_ref && file.file_ref.path.end_with?('Cocoa.framework')
end

tests = project.new_target(:unit_test_bundle, 'PitchLabTests', :osx, '15.0')
test_group = project.main_group.new_group('Tests', 'Tests/PitchLabCoreTests')
Dir.glob(File.join(root, 'Tests/PitchLabCoreTests', '*.swift')).sort.each do |path|
  tests.source_build_phase.add_file_reference(test_group.new_file(File.basename(path)))
end
tests.package_product_dependencies << product
test_link = project.new(Xcodeproj::Project::Object::PBXBuildFile)
test_link.product_ref = product
tests.frameworks_build_phase.files << test_link
tests.frameworks_build_phase.files.to_a.each do |file|
  file.remove_from_project if file.file_ref && file.file_ref.path.end_with?('Cocoa.framework')
end
tests.build_configurations.each do |config|
  s = config.build_settings
  s['SDKROOT'] = 'auto'
  s['SUPPORTED_PLATFORMS'] = 'macosx iphoneos iphonesimulator'
  s['TARGETED_DEVICE_FAMILY'] = '2'
  s['MACOSX_DEPLOYMENT_TARGET'] = '15.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
  s['SWIFT_VERSION'] = '5.0'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'org.bozuk.sinan.PitchLab.tests'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ENV.fetch('DEVELOPMENT_TEAM', '')
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@loader_path/../Frameworks', '@executable_path/Frameworks']
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
scheme.add_test_target(tests)
scheme.save_as(project.path, 'PitchLab', true)

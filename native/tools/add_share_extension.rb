#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Adds the ShareExtension target to the Flutter Runner Xcode project for one
# platform and wires BookmarkShareCore + Firebase Auth into it. Reproducible
# and idempotent: re-running it on an already-configured project changes
# nothing except re-applying bundle ids.
#
# Usage (from anywhere):
#   ruby native/tools/add_share_extension.rb ios
#   ruby native/tools/add_share_extension.rb macos
#
# Requires the `xcodeproj` gem (ships with CocoaPods).
#
# Signing: CODE_SIGN_STYLE = Automatic with DEVELOPMENT_TEAM left empty on
# purpose. Pick a team in Xcode (Runner and ShareExtension targets) once the
# Apple Developer account exists; see app/<platform>/SHARE_EXTENSION.md.

require 'xcodeproj'

PLATFORM = ARGV[0]
abort 'usage: add_share_extension.rb ios|macos' unless %w[ios macos].include?(PLATFORM)

APP_BUNDLE_ID = 'dev.bookmarkinbox.app'
OLD_BUNDLE_ID = 'dev.bookmarkinbox.bookmarkApp'
EXT_NAME = 'ShareExtension'
EXT_BUNDLE_ID = "#{APP_BUNDLE_ID}.#{EXT_NAME}"
# Must match the firebase-ios-sdk version FlutterFire pins with `exact:`
# (see firebase_core's Package.swift); Xcode can only resolve one version.
FIREBASE_SDK_VERSION = '13.1.1'
FIREBASE_SDK_URL = 'https://github.com/firebase/firebase-ios-sdk'
CORE_PACKAGE_PATH = '../../native/BookmarkShareCore' # relative to app/<platform>

repo_root = File.expand_path('../..', __dir__)
platform_dir = File.join(repo_root, 'app', PLATFORM)
project_path = File.join(platform_dir, 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)
ios = PLATFORM == 'ios'

runner = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'
runner_tests = project.targets.find { |t| t.name == 'RunnerTests' }

# --- 1. Bundle identifiers -------------------------------------------------
[runner, runner_tests].compact.each do |target|
  target.build_configurations.each do |config|
    id = config.build_settings['PRODUCT_BUNDLE_IDENTIFIER']
    next unless id&.start_with?(OLD_BUNDLE_ID)

    config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = id.sub(OLD_BUNDLE_ID, APP_BUNDLE_ID)
  end
end
unless ios
  app_info = File.join(platform_dir, 'Runner', 'Configs', 'AppInfo.xcconfig')
  text = File.read(app_info)
  File.write(app_info, text.sub("PRODUCT_BUNDLE_IDENTIFIER = #{OLD_BUNDLE_ID}", "PRODUCT_BUNDLE_IDENTIFIER = #{APP_BUNDLE_ID}"))
end

# macOS refuses to build (not just to run) a target whose entitlements include
# keychain-access-groups / application-groups without a development team. So
# while DEVELOPMENT_TEAM is empty, the *-NoTeam.entitlements variants
# (sandbox + network only) are used. xcconfig indirection picks them:
# BOOKMARK_NO_TEAM_SUFFIX_$(DEVELOPMENT_TEAM) resolves to "-NoTeam" only when
# the team is empty, so selecting a team in Xcode switches to the full files
# with no further edits.
def apply_macos_entitlements(project)
  { 'Runner' => nil, EXT_NAME => "#{EXT_NAME}/ShareExtension" }.each do |name, fixed|
    target = project.targets.find { |t| t.name == name } or next
    target.build_configurations.each do |config|
      base = fixed || (config.name == 'Release' ? 'Runner/Release' : 'Runner/DebugProfile')
      config.build_settings['BOOKMARK_NO_TEAM_SUFFIX_'] = '-NoTeam'
      config.build_settings['CODE_SIGN_ENTITLEMENTS'] = "#{base}$(BOOKMARK_NO_TEAM_SUFFIX_$(DEVELOPMENT_TEAM)).entitlements"
    end
  end
end

if project.targets.any? { |t| t.name == EXT_NAME }
  apply_macos_entitlements(project) unless ios
  project.save
  puts "#{EXT_NAME} already present in #{project_path}; bundle ids re-applied, nothing else changed."
  exit 0
end

# --- helpers -----------------------------------------------------------------
def add_package_product(project, target, package_ref, name)
  dep = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dep.product_name = name
  dep.package = package_ref
  target.package_product_dependencies << dep
  build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  build_file.product_ref = dep
  target.frameworks_build_phase.files << build_file
end

def file_ref_ending_with(project, suffix)
  project.files.find { |f| f.path&.end_with?(suffix) } or abort "file reference #{suffix} not found"
end

# --- 2. Swift packages -------------------------------------------------------
core_ref = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
core_ref.relative_path = CORE_PACKAGE_PATH
project.root_object.package_references << core_ref

firebase_ref = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
firebase_ref.repositoryURL = FIREBASE_SDK_URL
firebase_ref.requirement = { 'kind' => 'exactVersion', 'version' => FIREBASE_SDK_VERSION }
project.root_object.package_references << firebase_ref

# --- 3. Runner: inbox channel + entitlements --------------------------------
runner_group = project.main_group.children.find { |g| g.respond_to?(:path) && g.path == 'Runner' } or abort 'Runner group not found'
inbox_ref = runner_group.new_reference('InboxChannel.swift')
runner.source_build_phase.add_file_reference(inbox_ref)
add_package_product(project, runner, core_ref, 'BookmarkShareCore')
if ios
  runner_group.new_reference('Runner.entitlements')
  runner.build_configurations.each do |config|
    config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
  end
end
runner.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_STYLE'] = 'Automatic'
  config.build_settings['DEVELOPMENT_TEAM'] = ''
end

# --- 4. ShareExtension target -----------------------------------------------
deployment = ios ? runner.build_configurations.first.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] || '15.0' : '12.0'
ext = project.new_target(:app_extension, EXT_NAME, PLATFORM.to_sym, deployment, nil, :swift)

ext_group = project.main_group.new_group(EXT_NAME, EXT_NAME)
ext.source_build_phase.add_file_reference(ext_group.new_reference('ShareViewController.swift'))
if ios
  ext.source_build_phase.add_file_reference(ext_group.new_reference('ShareEnvironment.swift'))
else
  shared = ext_group.new_reference('../ios/ShareExtension/ShareEnvironment.swift', :project)
  shared.name = 'ShareEnvironment.swift'
  ext.source_build_phase.add_file_reference(shared)
end
ext_group.new_reference('Info.plist')
ext_group.new_reference('ShareExtension.entitlements')
ext_group.new_reference('README_GoogleService-Info.md')

add_package_product(project, ext, core_ref, 'BookmarkShareCore')
add_package_product(project, ext, firebase_ref, 'FirebaseAuth')
add_package_product(project, ext, firebase_ref, 'FirebaseCore')

# Flutter projects have Debug/Release/Profile; new_target only makes Debug/Release.
release = ext.build_configurations.find { |c| c.name == 'Release' }
runner.build_configurations.map(&:name).each do |name|
  next if ext.build_configurations.any? { |c| c.name == name }

  copy = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  copy.name = name
  copy.build_settings = release.build_settings.dup
  ext.build_configuration_list.build_configurations << copy
end

base_debug = file_ref_ending_with(project, ios ? 'Flutter/Debug.xcconfig' : 'Flutter-Debug.xcconfig')
base_release = file_ref_ending_with(project, ios ? 'Flutter/Release.xcconfig' : 'Flutter-Release.xcconfig')
ext.build_configurations.each do |config|
  # Flutter's xcconfig supplies FLUTTER_BUILD_NAME/NUMBER so versions match the app.
  config.base_configuration_reference = config.name == 'Debug' ? base_debug : base_release
  s = config.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = EXT_BUNDLE_ID
  s['INFOPLIST_FILE'] = "#{EXT_NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['CODE_SIGN_ENTITLEMENTS'] = "#{EXT_NAME}/ShareExtension.entitlements"
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ''
  s['SWIFT_VERSION'] = '5.0'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['CLANG_ENABLE_MODULES'] = 'YES'
  if ios
    s['TARGETED_DEVICE_FAMILY'] = '1,2'
    s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  else
    s['ENABLE_HARDENED_RUNTIME'] = 'YES'
    s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/../Frameworks', '@executable_path/../../../../Frameworks']
  end
end

# --- 5. Embed in Runner -------------------------------------------------------
runner.add_dependency(ext)
embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
embed.name = 'Embed Foundation Extensions'
embed.symbol_dst_subfolder_spec = :plug_ins
embed_file = embed.add_file_reference(ext.product_reference)
embed_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# Must run before Flutter's script phases, or Xcode reports "Cycle inside Runner".
first_script = runner.build_phases.index { |p| p.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) && runner.build_phases.index(p) > runner.build_phases.index(runner.resources_build_phase) }
runner.build_phases.insert(first_script || runner.build_phases.length, embed)

apply_macos_entitlements(project) unless ios
project.save

# --- 6. Shared scheme for building the extension directly ---------------------
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(ext)
scheme.save_as(project_path, EXT_NAME, true)

puts "Added #{EXT_NAME} (#{EXT_BUNDLE_ID}) to #{project_path}"

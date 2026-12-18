require 'json'

package = JSON.parse(File.read(File.join(__dir__, '..', 'package.json')))

# Minimal podspec required by expo-modules-autolinking for module discovery.
# On Expo SDK 59+ (ios.useCocoaPods: false), iOS builds strictly via Package.swift (SwiftPM).
Pod::Spec.new do |s|
  s.name           = 'ExpoLiteRTLM'
  s.version        = package['version']
  s.summary        = package['description']
  s.description    = package['description']
  s.license        = package['license']
  s.author         = package['author']
  s.homepage       = package['homepage']
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '6.0'
  s.source         = { :git => package['repository'] }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files   = '**/*.swift'
end

// swift-tools-version: 6.2
import PackageDescription

// Expo's SwiftPM plugin builds this manifest through a symlink to this directory at
// `<app>/ios/build/generated/autolinking/expo/direct/expo-litert-lm`. Relative package paths
// such as `../ExpoModulesCoreHeaders` resolve against that symlink, not against this directory.
let package = Package(
  name: "expo-litert-lm",
  platforms: [
    .iOS("16.4")
  ],
  products: [
    .library(name: "ExpoLiteRTLM", targets: ["ExpoLiteRTLM"])
  ],
  dependencies: [
    .package(path: "../ExpoModulesCoreHeaders")
  ],
  targets: [
    // Google's official prebuilt CLiteRTLM.xcframework for iOS (v0.21.0) —
    // avoids cloning the multi-GB google-ai-edge/LiteRT-LM git monorepo.
    .binaryTarget(
      name: "CLiteRTLM",
      url: "https://github.com/google-ai-edge/LiteRT-LM/releases/download/v0.21.0/CLiteRTLM.xcframework.zip",
      checksum: "1bc82b9f478bd4dff4435adf8c23ebf499aa1891c44240a79476b916c7fa5ec5"
    ),
    .target(
      name: "LiteRTLM",
      dependencies: ["CLiteRTLM"],
      path: "ios/LiteRTLM"
    ),
    .target(
      name: "ExpoLiteRTLM",
      dependencies: [
        .product(name: "ExpoModulesCoreHeaders", package: "ExpoModulesCoreHeaders"),
        "LiteRTLM"
      ],
      path: "ios",
      exclude: ["ExpoLiteRTLM.podspec", "LiteRTLM"]
    )
  ],
  swiftLanguageModes: [.v5]
)

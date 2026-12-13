// swift-tools-version:6.2
import PackageDescription

let package = Package(
  name: "stripbar",
  platforms: [.macOS(.v26)],
  targets: [
    // The system-wide Touch Bar calls are private AppKit and DFRFoundation
    // API; Swift can only see them through an Objective-C header.
    .target(name: "TouchBarPrivate"),
    .executableTarget(name: "stripbar", dependencies: ["TouchBarPrivate"]),
  ]
)

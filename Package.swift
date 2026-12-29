// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MediaManager",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MediaManager", linkerSettings: [.linkedLibrary("sqlite3")])]
)

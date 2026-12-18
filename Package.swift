// swift-tools-version: 5.9
import PackageDescription
import Foundation
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let package = Package(name: "QuickTakePOC", platforms: [.macOS(.v13)],
    products: [.library(name: "QuickTakeCore", targets: ["QuickTakeCore"]),
               .executable(name: "QuickTakeCLI", targets: ["QuickTakeCLI"])],
    dependencies: [.package(path: "../EntregaDriver")],
    targets: [
        .target(name: "CSerial", path: "Serial", exclude: FileManager.default.fileExists(atPath: root + "/Serial/transport-test.c") ? ["transport-test.c"] : [], publicHeadersPath: "include"),
        .target(name: "QuickTakeCore", dependencies: ["CSerial", .product(name: "EntregaDriver", package: "EntregaDriver")], path: "Core"),
        .executableTarget(name: "QuickTakeCLI", dependencies: ["QuickTakeCore", .product(name: "EntregaDriver", package: "EntregaDriver")], path: "CLI"),
        .target(name: "QuickTakeAppSupport", dependencies: ["QuickTakeCore", .product(name: "EntregaDriver", package: "EntregaDriver")], path: "App", resources: [.copy("AdapterImages")]),
    ] + (FileManager.default.fileExists(atPath: root + "/LibraryTests") ? [.testTarget(name: "PhotoLibraryTests", dependencies: ["QuickTakeAppSupport"], path: "LibraryTests")] : [])
      + (FileManager.default.fileExists(atPath: root + "/Tests") ? [.testTarget(name: "QuickTakeCoreTests", dependencies: ["QuickTakeCore"], path: "Tests")] : []))

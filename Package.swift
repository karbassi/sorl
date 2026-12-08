// swift-tools-version: 6.2
import Foundation
import PackageDescription

let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltTestingLib = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
let usingCLT: Bool = {
    let developerDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
        ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"))
        ?? "/Library/Developer/CommandLineTools"
    return developerDir.contains("CommandLineTools") && FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework")
}()
let testingSwiftFlags: [SwiftSetting] = usingCLT ? [.unsafeFlags(["-F", cltFrameworks])] : []
let testingLinkFlags: [LinkerSetting] = usingCLT
    ? [.unsafeFlags(["-F", cltFrameworks, "-Xlinker", "-rpath", "-Xlinker", cltFrameworks, "-Xlinker", "-rpath", "-Xlinker", cltTestingLib])]
    : []

let package = Package(
    name: "Sorl",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "Vendor/KeyboardShortcuts"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(
            name: "SorlCore",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .unsafeFlags(["-enable-testing"], .when(configuration: .debug)),
            ]
        ),
        .executableTarget(
            name: "Sorl",
            dependencies: [
                "SorlCore",
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        ),
        .executableTarget(
            name: "SorlSelfTest",
            dependencies: ["SorlCore"],
            swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault")] + testingSwiftFlags,
            linkerSettings: testingLinkFlags
        ),
    ]
)

// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "LidGlow",
    platforms: [.macOS(.v14)],
    products: [
        // 核心库：设备访问、后端、特效曲线、诊断。命令行工具和以后的菜单栏 App 都用它
        .library(name: "LidGlowKit", targets: ["LidGlowKit"]),
        // 命令行工具
        .executable(name: "logoctl", targets: ["logoctl"]),
        // 菜单栏 App（用 scripts/build-app.sh 打包成 LidGlow.app）
        .executable(name: "LidGlowApp", targets: ["LidGlowApp"]),
    ],
    targets: [
        .target(
            name: "LidGlowKit",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(name: "logoctl", dependencies: ["LidGlowKit"]),
        .executableTarget(name: "LidGlowApp", dependencies: ["LidGlowKit"]),
        .testTarget(name: "LidGlowKitTests", dependencies: ["LidGlowKit"]),
    ]
)

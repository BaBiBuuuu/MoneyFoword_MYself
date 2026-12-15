// swift-tools-version: 5.10
// KakeiboCore: 解析・照合・残高・集計などの規則（SAD AD-02）。Foundation のみに依存する。
import PackageDescription

let package = Package(
    name: "KakeiboCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KakeiboCore", targets: ["KakeiboCore"])
    ],
    targets: [
        .target(
            name: "KakeiboCore",
            resources: [
                .copy("Resources/Templates"),
                .copy("Resources/Samples")
            ]
        ),
        .testTarget(
            name: "KakeiboCoreTests",
            dependencies: ["KakeiboCore"]
        )
    ]
)

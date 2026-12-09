// swift-tools-version: 6.2
import PackageDescription

// iPadOS 26 は SwiftPM では .iOS(.v26)。これを書ける tools version は 6.2 以降。
// GitKit 2.21.0 自身は swift-tools-version 6.1、platforms は iOS 16 / macOS 13。
// macOS 13 は依存の下限に合わせたもので、Mac アプリは作らない。
// Linux は platforms に列挙しない。GitKit と同様、列挙していないホストでもビルドする。
let package = Package(
    name: "IOSGitCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v13),
    ],
    products: [
        .library(name: "IOSGitCore", targets: ["IOSGitCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Cocoanetics/GitKit", exact: "2.21.0"),
    ],
    targets: [
        .target(
            name: "IOSGitCore",
            dependencies: [
                .product(name: "GitKit", package: "GitKit"),
            ]
        ),
        .testTarget(
            name: "IOSGitCoreTests",
            dependencies: [
                "IOSGitCore",
                .product(name: "GitKit", package: "GitKit"),
            ]
        ),
    ]
)

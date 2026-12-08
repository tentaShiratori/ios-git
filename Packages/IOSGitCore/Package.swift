// swift-tools-version: 6.2
import PackageDescription

// iPadOS 26 は SwiftPM では .iOS(.v26)。これを書ける tools version は 6.2 以降。
// GitKit 2.20.1 自身は swift-tools-version 6.1、platforms は iOS 16 / macOS 13。
// 2.21.0 は PrivateIndex.refresh の `let scan = … { try scan(paths:) }` を
// Xcode 26.3 の Swift 6.2.3 が型推論できず、この Intel Mac ではビルドできない。
// 26.4 以降の Xcode は macOS 26.2 以上が要る。使っている公開 API は 2.20.1 にある。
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
        .package(url: "https://github.com/Cocoanetics/GitKit", exact: "2.20.1"),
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

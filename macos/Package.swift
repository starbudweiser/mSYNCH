// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "mSYNCH",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "mSYNCH", targets: ["mSYNCH"])
    ],
    targets: [
        .executableTarget(
            name: "mSYNCH",
            path: "Sources",
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ]
        ),
        .testTarget(
            name: "mSYNCHTests",
            dependencies: ["mSYNCH"],
            path: "Tests/mSYNCHTests"
        )
    ]
)

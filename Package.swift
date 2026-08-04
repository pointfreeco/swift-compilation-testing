// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "swift-compilation-testing",
  platforms: [
    .iOS(.v13),
    .macOS(.v10_15),
    .tvOS(.v13),
    .watchOS(.v6),
  ],
  products: [
    .library(
      name: "CompilationTesting",
      targets: ["CompilationTesting"]
    )
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-debug-snapshots", from: "0.4.0"),
    .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.19.0"),
  ],
  targets: [
    .target(
      name: "CompilationTesting",
      dependencies: [
        .product(name: "InlineSnapshotTesting", package: "swift-snapshot-testing")
      ]
    ),
    .testTarget(
      name: "CompilationTestingTests",
      dependencies: [
        "CompilationTesting",
        .product(name: "DebugSnapshots", package: "swift-debug-snapshots"),
      ]
    ),
  ]
)

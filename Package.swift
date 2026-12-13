// swift-tools-version: 6.2

import CompilerPluginSupport
import PackageDescription

let package = Package(
  name: "swift-compilation-testing",
  platforms: [
    .iOS(.v13),
    .macOS(.v13),
    .tvOS(.v13),
    .watchOS(.v6),
  ],
  products: [
    .library(
      name: "CompilationTesting",
      targets: ["CompilationTesting"]
    ),
    .library(
      name: "DynamicLibrary",
      type: .dynamic,
      targets: ["DynamicLibrary"]
    ),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.19.7"),
    .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.0.0"),
    .package(url: "https://github.com/swiftlang/swift-subprocess", from: "1.0.0"),
    .package(url: "https://github.com/swiftlang/swift-syntax", "509.0.0"..<"605.0.0"),
  ],
  targets: [
    .target(
      name: "CompilationTesting",
      dependencies: [
        .product(name: "InlineSnapshotTesting", package: "swift-snapshot-testing"),
        .product(
          name: "Subprocess",
          package: "swift-subprocess",
          condition: .when(platforms: [.macOS, .linux, .windows])
        ),
      ]
    ),
    .testTarget(
      name: "CompilationTestingTests",
      dependencies: [
        "CompilationTesting",
        "CLibraryWrapper",
        "CodegenFixtures",
        "CustomModuleMapLibrary",
        "DynamicLibrary",
        "SystemLibraryWrapper",
        "TestMacros",
      ]
    ),
    .target(
      name: "DynamicLibrary",
      path: "Tests/DynamicLibrary"
    ),
    .target(
      name: "CLibrary",
      path: "Tests/CLibrary"
    ),
    .target(
      name: "CodegenFixtures",
      path: "Tests/CodegenFixtures"
    ),
    .executableTarget(
      name: "CodegenTool",
      dependencies: ["CodegenFixtures"],
      path: "Tests/CodegenTool"
    ),
    .target(
      name: "CLibraryWrapper",
      dependencies: ["CLibrary"],
      path: "Tests/CLibraryWrapper"
    ),
    .target(
      name: "CustomModuleMapLibrary",
      path: "Tests/CustomModuleMapLibrary"
    ),
    .systemLibrary(
      name: "SystemLibrary",
      path: "Tests/SystemLibrary"
    ),
    .target(
      name: "SystemLibraryWrapper",
      dependencies: ["SystemLibrary"],
      path: "Tests/SystemLibraryWrapper"
    ),
    .target(
      name: "TestMacros",
      dependencies: ["TestMacrosPlugin"],
      path: "Tests/TestMacros"
    ),
    .macro(
      name: "TestMacrosPlugin",
      dependencies: [
        .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
        .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
      ],
      path: "Tests/TestMacrosPlugin"
    ),
  ]
)

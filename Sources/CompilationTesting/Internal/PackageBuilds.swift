#if os(macOS) || os(Linux) || os(Windows)
  import Foundation

  private final class BundleLocator {}

  /// Search path flags for the current test's build directory, so that compiled code can import
  /// the modules of the package under test.
  ///
  /// The build directory is located from the running test executable itself, and probes the
  /// layouts of SwiftPM's native build system ('debug/Modules'), the Swift Build system and
  /// Xcode ('Products/Debug' with loose '.swiftmodule's and 'PackageFrameworks'), on Apple
  /// platforms, Linux, and Windows.
  let testModuleSearchFlags: [SwiftFlag] = {
    var directories: [URL] = []
    func addCandidate(_ url: URL) {
      let url = url.resolvingSymlinksInPath()
      guard !directories.contains(where: { $0.path == url.path }) else { return }
      directories.append(url)
      if url.lastPathComponent == "PackageFrameworks" {
        addCandidate(url.deletingLastPathComponent())
      }
    }
    #if canImport(ObjectiveC)
      // NB: This library is linked into the running test bundle, which lives in the build's
      //     products directory.
      addCandidate(Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent())
    #endif
    if let executable = CommandLine.arguments.first {
      addCandidate(URL(fileURLWithPath: executable).deletingLastPathComponent())
    }

    return directories.flatMap(searchFlags(forBuildDirectory:))
  }()

  private func searchFlags(forBuildDirectory directory: URL) -> [SwiftFlag] {
    let fileManager = FileManager.default
    let contents = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
    var flags: [SwiftFlag] = []
    let modules = directory.appendingPathComponent("Modules")
    if fileManager.fileExists(atPath: modules.path) {
      flags.append(.importPath(modules))
    }
    if contents.contains(where: { $0.hasSuffix(".swiftmodule") }) {
      flags.append(.importPath(directory))
    }
    let packageFrameworks = directory.appendingPathComponent("PackageFrameworks")
    if fileManager.fileExists(atPath: packageFrameworks.path) {
      flags.append(.frameworkPath(packageFrameworks))
    }
    if contents.contains(where: { $0.hasSuffix(".framework") }) {
      flags.append(.frameworkPath(directory))
    }
    for item in contents.sorted() {
      let url = directory.appendingPathComponent(item)
      guard url.pathExtension.isEmpty || url.pathExtension == "exe"
      else { continue }
      var isDirectory: ObjCBool = false
      guard
        fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
        !isDirectory.boolValue,
        fileManager.isExecutableFile(atPath: url.path)
      else { continue }
      flags.append(
        .loadPluginExecutable(url, module: url.deletingPathExtension().lastPathComponent)
      )
    }
    return flags
  }

  private let packageBuildCache = LockIsolated<[String: [SwiftFlag]]>([:])

  /// Builds the given targets of the package containing the test file using the given compiler's
  /// toolchain, and returns search path flags for the resulting build directory.
  ///
  /// Builds are incremental, in a scratch directory per compiler invocation
  /// ('.build/diagnostics-snapshots/<compiler>'), and results are cached for the life of the test
  /// process.
  func buildPackage(
    targets: [String],
    compiler: SwiftCompiler,
    testFilePath: StaticString
  ) throws -> [SwiftFlag] {
    let fileManager = FileManager.default
    var packageRoot = URL(fileURLWithPath: "\(testFilePath)").deletingLastPathComponent()
    while !fileManager.fileExists(
      atPath: packageRoot.appendingPathComponent("Package.swift").path
    ) {
      let parent = packageRoot.deletingLastPathComponent()
      guard parent.path != packageRoot.path
      else {
        throw CompilerError(
          description: """
            Could not locate 'Package.swift' in any directory containing the test file.
            """
        )
      }
      packageRoot = parent
    }

    guard let build = compiler.packageBuildInvocation()
    else {
      throw CompilerError(
        description: """
          Could not derive a 'swift build' invocation from the compiler \
          '\(compiler.executable.path)'. Targets can only be built with compilers whose \
          executable is 'swift', 'swiftc', 'swiftly', or 'xcrun'.
          """
      )
    }

    let slug = ([compiler.executable.lastPathComponent]
      + compiler.arguments
      + [compiler.sdk?.lastPathComponent].compactMap { $0 })
      .joined(separator: "-")
      .map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "+" || $0 == "-" ? $0 : "-" }
    let scratchDirectory = packageRoot
      .appendingPathComponent(".build")
      .appendingPathComponent("diagnostics-snapshots")
      .appendingPathComponent(String(slug))
    let cacheKey = "\(scratchDirectory.path)|\(targets.sorted().joined(separator: ","))"
    if let cached = packageBuildCache.withLock({ $0[cacheKey] }) {
      return cached
    }

    // NB: The build's environment is hermetic rather than inherited: the test runner's
    //     environment is full of variables pinning the toolchain that built the tests, which can
    //     leak into the pinned toolchain's build and break it.
    let inherited = ProcessInfo.processInfo.environment
    var environment: [String: String] = [:]
    for key in ["HOME", "TMPDIR", "USER", "LOGNAME"] {
      environment[key] = inherited[key]
    }
    environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    if let overrides = compiler.environment {
      environment.merge(overrides) { $1 }
    }
    if let sdk = compiler.sdk {
      environment["SDKROOT"] = sdk.path
      if let developerDirectory = developerDirectory(forSDK: sdk) {
        environment["DEVELOPER_DIR"] = developerDirectory
      }
    }
    let commonArguments = [
      "--package-path", packageRoot.path,
      "--scratch-path", scratchDirectory.path,
    ]
    for target in Set(targets).sorted() {
      let result = try run(
        executable: build.executable,
        arguments: build.arguments + commonArguments + ["--target", target],
        environment: environment
      )
      guard result.status == 0
      else {
        throw CompilerError(
          description: """
            'swift build --target \(target)' exited with code \(result.status): …

            \(result.standardOutput.suffix(4_000))
            \(result.standardError.suffix(4_000))
            """
        )
      }
    }
    let binPath = try run(
      executable: build.executable,
      arguments: build.arguments + commonArguments + ["--show-bin-path"],
      environment: environment
    )
    guard
      let binDirectory = binPath.standardOutput
        .split(separator: "\n", omittingEmptySubsequences: true)
        .last
        .map({ String($0).trimmingCharacters(in: .whitespaces) }),
      !binDirectory.isEmpty
    else {
      throw CompilerError(
        description: """
          'swift build --show-bin-path' produced no output: …

          \(binPath.standardError.suffix(4_000))
          """
      )
    }

    let flags = searchFlags(
      forBuildDirectory: URL(fileURLWithPath: binDirectory).resolvingSymlinksInPath()
    )
    packageBuildCache.withLock { $0[cacheKey] = flags }
    return flags
  }

  /// The developer directory of the Xcode installation containing the given SDK, or `nil` if the
  /// SDK does not live inside one.
  ///
  /// Platform framework search paths (XCTest, Testing, etc.) are resolved from the active
  /// developer directory, not the SDK, so a pinned SDK must pin its Xcode too or an older
  /// compiler will encounter '.swiftinterface' files generated by a newer one.
  func developerDirectory(forSDK sdk: URL) -> String? {
    guard let range = sdk.path.range(of: "/Contents/Developer/")
    else { return nil }
    return String(sdk.path[..<range.lowerBound]) + "/Contents/Developer"
  }
#endif

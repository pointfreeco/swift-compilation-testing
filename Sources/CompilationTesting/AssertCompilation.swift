#if os(macOS) || os(Linux) || os(Windows)
  import Foundation
  import InlineSnapshotTesting
  @_spi(Internals) import SnapshotTesting

  /// Asserts that a given piece of Swift source code emits certain diagnostics when compiled.
  ///
  /// The code is type-checked using a Swift compiler, and any diagnostics produced are rendered
  /// inline into the test file as a snapshot:
  ///
  /// ```swift
  /// assertCompilation {
  ///   """
  ///   let x = 1
  ///   let y = x + "!"
  ///   """
  /// } diagnostics: {
  ///   """
  ///   let y = x + "!"
  ///             ˄
  ///             ╰─ error: binary operator '+' cannot be applied to operands of type 'Int' and 'String'
  ///             ╰─ note: overloads for '+' exist with these partially matching parameter lists: (Int, Int), (String, String)
  ///   """
  /// }
  /// ```
  ///
  /// If the code compiles cleanly, no `diagnostics` closure is required.
  ///
  /// The modules of the package under test are automatically importable, and its macro plugins
  /// automatically loaded, so the tool can snapshot the diagnostics your own library produces:
  ///
  /// ```swift
  /// assertCompilation {
  ///   """
  ///   import MyLibrary
  ///   useDeprecatedSymbol()
  ///   """
  /// }
  /// ```
  ///
  /// By default the code is compiled with the toolchain's default compiler (`xcrun swiftc` on
  /// Apple platforms, `swiftc` from the path elsewhere), but this is customizable, as are the
  /// flags passed to the compiler:
  ///
  /// ```swift
  /// assertCompilation(
  ///   compiler: .swiftly("6.2.0"),
  ///   flags: [.languageMode(.v5), .warningsAsErrors]
  /// ) {
  ///   """
  ///   // …
  ///   """
  /// }
  /// ```
  ///
  /// Both the compiler and flags can also be applied to entire scopes using the
  /// ``Testing/Trait/compilation(compiler:flags:building:)`` trait or the
  /// `withCompilationTesting` function. A compiler passed here overrides any ambient compiler,
  /// while flags passed here are appended after any ambient flags.
  ///
  /// - Parameters:
  ///   - compiler: The Swift compiler to invoke. Defaults to any ambient compiler, or
  ///     ``SwiftCompiler/default``.
  ///   - flags: Additional flags to pass to the Swift compiler, _e.g._
  ///     `[.languageMode(.v6)]`, `[.strictConcurrency(.complete)]`, etc. Appended after any
  ///     ambient flags.
  ///   - targets: Targets of the package under test to build with the given compiler's
  ///     toolchain, making their modules importable, _e.g._ `["MyLibrary"]`. Binary Swift
  ///     modules can only be read by the exact compiler version that produced them, so a test
  ///     that pins a `compiler` and imports a module of the package under test must rebuild that
  ///     module with the pinned toolchain. Builds are incremental and cached per toolchain in
  ///     '.build/diagnostics-snapshots'. When omitted, the modules already built for the running
  ///     test are importable instead, which is compatible with the default compiler only.
  ///   - message: An optional description of the assertion, for inclusion in test results.
  ///   - record: Whether or not to record a new reference.
  ///   - code: The Swift source code to compile.
  ///   - expected: An optional closure that returns a previously generated snapshot of the
  ///     compiler's diagnostics. When omitted, the library will automatically write a snapshot into
  ///     your test file at the call site of the assertion.
  ///   - fileID: The file ID in which failure occurred.
  ///   - filePath: The file in which failure occurred.
  ///   - function: The function where the assertion occurs.
  ///   - line: The line number on which failure occurred.
  ///   - column: The column on which failure occurred.
  public func assertCompilation(
    compiler: SwiftCompiler? = nil,
    flags: [SwiftFlag] = [],
    building targets: [String]? = nil,
    message: @autoclosure () -> String = "",
    record: SnapshotTestingConfiguration.Record? = nil,
    of code: () -> String,
    diagnostics expected: (() -> String)? = nil,
    fileID: StaticString = #fileID,
    file filePath: StaticString = #filePath,
    function: StaticString = #function,
    line: UInt = #line,
    column: UInt = #column
  ) {
    let source = code()
    let configuration = CompilationTestingConfiguration.current
    let compiler = compiler ?? configuration?.compiler ?? .default
    let targets = (configuration?.building ?? []) + (targets ?? [])
    let actual: String?
    do {
      let searchFlags =
        targets.isEmpty
        ? testModuleSearchFlags
        : try buildPackage(targets: targets, compiler: compiler, testFilePath: filePath)
      let flags = (searchFlags + (configuration?.flags ?? []) + flags)
        .flatMap(\.arguments)
      let diagnostics = try compile(source, compiler: compiler, flags: flags)
      actual = diagnostics.isEmpty ? nil : render(diagnostics: diagnostics, in: source)
    } catch {
      recordIssue(
        "Failed to compile: \(error)",
        fileID: fileID,
        filePath: filePath,
        line: line,
        column: column
      )
      return
    }
    guard actual != nil || expected != nil
    else { return }
    assertInlineSnapshot(
      of: actual,
      as: .lines,
      message: message(),
      record: record,
      syntaxDescriptor: InlineSnapshotSyntaxDescriptor(
        trailingClosureLabel: "diagnostics",
        trailingClosureOffset: 1
      ),
      matches: expected,
      fileID: fileID,
      file: filePath,
      function: function,
      line: line,
      column: column
    )
  }

  // MARK: - Private

  private struct CompilerDiagnostic {
    var line: Int
    var column: Int
    var severity: String
    var message: String
  }

  private func compile(
    _ source: String,
    compiler: SwiftCompiler,
    flags: [String]
  ) throws -> [CompilerDiagnostic] {
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("swift-diagnostics-snapshots")
      .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: temporaryDirectory, withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
    // NB: Naming the file "main.swift" allows top-level statements.
    let sourceURL = temporaryDirectory.appendingPathComponent("main.swift")
    try source.write(to: sourceURL, atomically: true, encoding: .utf8)

    let process = Process()
    process.executableURL = compiler.executable
    // NB: Flags the library depends on come after the caller's so that they always win.
    //
    // NB: '-emit-sil' (rather than '-typecheck') runs the compiler's mandatory SIL passes, which
    //     produce diagnostics type checking alone does not: region isolation ('sending'), definite
    //     initialization, noncopyable consume checking, etc. The SIL output itself is discarded.
    process.arguments =
      compiler.arguments
      + (compiler.sdk.map { ["-sdk", $0.path] } ?? [])
      + flags
      + [
        "-emit-sil",
        "-o", temporaryDirectory.appendingPathComponent("main.sil").path,
        "-diagnostic-style", "llvm",
        sourceURL.path,
      ]
    if let environment = environment(for: compiler) {
      process.environment = environment
    }
    process.currentDirectoryURL = temporaryDirectory
    let standardError = Pipe()
    process.standardOutput = Pipe()
    process.standardError = standardError
    try process.run()
    let outputData = standardError.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(decoding: outputData, as: UTF8.self)

    var diagnostics: [CompilerDiagnostic] = []
    for outputLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
      // NB: Diagnostics take the form "<path>:<line>:<column>: <severity>: <message>". Other
      //     lines (source echoes, caret markers, fix-its) are ignored.
      let components = outputLine.split(
        separator: ":", maxSplits: 4, omittingEmptySubsequences: false
      )
      guard
        components.count == 5,
        let line = Int(components[1]),
        let column = Int(components[2]),
        case let severity = components[3].trimmingCharacters(in: .whitespaces),
        ["error", "warning", "note", "remark"].contains(severity)
      else { continue }
      diagnostics.append(
        CompilerDiagnostic(
          line: line,
          column: column,
          severity: severity,
          message: components[4].trimmingCharacters(in: .whitespaces)
        )
      )
    }
    guard !diagnostics.isEmpty || process.terminationStatus == 0
    else {
      throw CompilerError(
        description: """
          '\(compiler.executable.lastPathComponent)' exited with code \
          \(process.terminationStatus): …

          \(output)
          """
      )
    }
    return diagnostics
  }

  /// The environment for a compiler process, deriving 'DEVELOPER_DIR' when the compiler pins an
  /// SDK that lives inside an Xcode installation, and 'SDKROOT' when nothing pins an SDK at all.
  private func environment(for compiler: SwiftCompiler) -> [String: String]? {
    guard compiler.environment == nil
    else { return compiler.environment }
    if let sdk = compiler.sdk {
      guard let developerDirectory = developerDirectory(forSDK: sdk)
      else { return nil }
      var environment = ProcessInfo.processInfo.environment
      environment["DEVELOPER_DIR"] = developerDirectory
      return environment
    }
    #if os(macOS)
      if let sdkRoot = defaultSDKRoot {
        var environment = ProcessInfo.processInfo.environment
        environment["SDKROOT"] = sdkRoot
        return environment
      }
    #endif
    return nil
  }

  #if os(macOS)
    /// The macOS SDK matching the running test host, used to pin 'SDKROOT' when the compiler
    /// does not pin an SDK of its own.
    ///
    /// Without this, swiftc falls back to its own SDK resolution, which on machines with
    /// multiple toolchains (or a stale CommandLineTools installation) can disagree with the SDK
    /// the running tests were built against, breaking imports of the package under test's
    /// modules. The test host's 'DYLD_FRAMEWORK_PATH' reveals the Xcode installation it actually
    /// runs against, and is preferred over an inherited 'SDKROOT', which the test runner can set
    /// to an SDK other than the one it built with.
    private let defaultSDKRoot: String? = {
      let environment = ProcessInfo.processInfo.environment
      var developerDirectories: [String] = []
      for path in (environment["DYLD_FRAMEWORK_PATH"] ?? "").split(separator: ":") {
        if let range = path.range(of: "/Contents/Developer/") {
          developerDirectories.append(String(path[..<range.lowerBound]) + "/Contents/Developer")
        }
      }
      if environment["SDKROOT"] == nil,
        let result = try? run(
          executable: URL(fileURLWithPath: "/usr/bin/xcode-select"),
          arguments: ["-p"]
        ),
        result.status == 0
      {
        let developerDirectory = result.standardOutput
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if !developerDirectory.isEmpty {
          developerDirectories.append(developerDirectory)
        }
      }
      for developerDirectory in developerDirectories {
        let sdk = URL(fileURLWithPath: developerDirectory)
          .appendingPathComponent("Platforms")
          .appendingPathComponent("MacOSX.platform")
          .appendingPathComponent("Developer")
          .appendingPathComponent("SDKs")
          .appendingPathComponent("MacOSX.sdk")
        if FileManager.default.fileExists(atPath: sdk.path) {
          return sdk.path
        }
      }
      return nil
    }()
  #endif

  private func render(diagnostics: [CompilerDiagnostic], in source: String) -> String {
    let sourceLines = source.components(separatedBy: "\n")
    var groups: [(line: Int, column: Int, diagnostics: [CompilerDiagnostic])] = []
    for diagnostic in diagnostics {
      if let index = groups.firstIndex(
        where: { $0.line == diagnostic.line && $0.column == diagnostic.column }
      ) {
        groups[index].diagnostics.append(diagnostic)
      } else {
        groups.append((diagnostic.line, diagnostic.column, [diagnostic]))
      }
    }

    var renderedLines: [String] = []
    for group in groups {
      let sourceLine =
        group.line - 1 < sourceLines.count && group.line > 0
        ? sourceLines[group.line - 1]
        : ""
      let indent = String(sourceLine.prefix(max(0, group.column - 1)).map { $0 == "\t" ? $0 : " " })
      renderedLines.append(sourceLine)
      renderedLines.append("\(indent)˄")
      for diagnostic in group.diagnostics {
        renderedLines.append("\(indent)╰─ \(diagnostic.severity): \(diagnostic.message)")
      }
    }
    return renderedLines.joined(separator: "\n")
  }
#endif

#if os(macOS) || os(Linux) || os(Windows)
  import Foundation
  import InlineSnapshotTesting
  @_spi(Internals) import SnapshotTesting
  import Subprocess

  /// Asserts that a given piece of Swift source code emits certain diagnostics when compiled.
  ///
  /// The code is type-checked using a Swift compiler, and any diagnostics produced are rendered
  /// inline into the test file as a snapshot:
  ///
  /// ```swift
  /// await assertCompilation {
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
  /// await assertCompilation {
  ///   """
  ///   import MyLibrary
  ///   useDeprecatedSymbol()
  ///   """
  /// }
  /// ```
  ///
  /// The code is compiled with the `swiftc` available to the test process. Flags passed to the
  /// compiler are customizable:
  ///
  /// ```swift
  /// await assertCompilation(
  ///   flags: [.languageMode(.v5), .warningsAsErrors]
  /// ) {
  ///   """
  ///   // …
  ///   """
  /// }
  /// ```
  ///
  /// Flags can also be applied to entire scopes using the
  /// ``Testing/Trait/compilation(flags:)`` trait or the `withCompilationTesting` function. Flags
  /// passed here are appended after any ambient flags.
  ///
  /// - Parameters:
  ///   - flags: Additional flags to pass to the Swift compiler, _e.g._
  ///     `[.languageMode(.v6)]`, `[.strictConcurrency(.complete)]`, etc. Appended after any
  ///     ambient flags.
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
    flags: [SwiftFlag] = [],
    message: @autoclosure () -> String = "",
    record: SnapshotTestingConfiguration.Record? = nil,
    of code: () -> String,
    diagnostics expected: (() -> String)? = nil,
    fileID: StaticString = #fileID,
    file filePath: StaticString = #filePath,
    function: StaticString = #function,
    line: UInt = #line,
    column: UInt = #column
  ) async {
    let source = code()
    let actual: String?
    do {
      let flags = (testModuleSearchFlags + CompilationTesting.flags + flags)
        .flatMap(\.arguments)
      let diagnostics = try await compile(source, flags: flags)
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

  private struct CompilerError: Error, CustomStringConvertible {
    var description: String
  }

  private func compile(
    _ source: String,
    flags: [String]
  ) async throws -> [CompilerDiagnostic] {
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

    // NB: Flags the library depends on come after the caller's so that they always win.
    //
    // NB: '-emit-sil' (rather than '-typecheck') runs the compiler's mandatory SIL passes, which
    //     produce diagnostics type checking alone does not: region isolation ('sending'), definite
    //     initialization, noncopyable consume checking, etc. The SIL output itself is discarded.
    let arguments =
      flags + [
        "-emit-sil",
        "-o", temporaryDirectory.appendingPathComponent("main.sil").path,
        "-diagnostic-style", "llvm",
        sourceURL.path,
      ]

    let executable =
      ProcessInfo.processInfo.environment["SWIFT_EXEC"]
      .map { Subprocess.Executable.path(.init($0)) }
      ?? .name("swiftc")

    let result = try await Subprocess.run(
      executable,
      arguments: Arguments(arguments),
      workingDirectory: .init(temporaryDirectory.path),
      output: .discarded,
      error: .string(limit: .max)
    )
    let output = result.standardError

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
    guard !diagnostics.isEmpty || result.terminationStatus.isSuccess
    else {
      throw CompilerError(
        description: """
          'swiftc' terminated with status \(result.terminationStatus): …

          \(output)
          """
      )
    }
    return diagnostics
  }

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

import Foundation
import InlineSnapshotTesting
import Subprocess
import Testing

#if canImport(System)
  import System
#else
  import SystemPackage
#endif

/// Asserts that a given piece of Swift source code emits certain diagnostics when compiled.
///
/// By default, the code is parsed as a library source file and type-checked using the Swift
/// compiler. Any diagnostics produced are rendered inline into the test file as a string:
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
///   @MyMacro struct Foo {}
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
/// See <doc:Configuration> for more information on configuring how snapshots are recorded.
///
/// - Parameters:
///   - mode: The compilation mode to use, or `nil` to inherit the ambient mode. The root default
///     is ``CompilationMode/library``.
///   - imports: Additional module names to import. Appended after any ambient imports.
///   - flags: Additional flags to pass to the Swift compiler, _e.g._
///     `[.languageMode(.v6)]`, `[.strictConcurrency(.complete)]`, etc. Appended after any
///     ambient flags.
///   - message: An optional description of the assertion, for inclusion in test results.
///   - record: The snapshot recording mode, or `nil` to inherit the ambient mode.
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
  mode: CompilationMode? = nil,
  imports: [String] = [],
  flags: [SwiftFlag] = [],
  message: @autoclosure () -> String = "",
  record: RecordMode? = nil,
  of code: () -> String,
  diagnostics expected: (() -> String)? = nil,
  fileID: StaticString = #fileID,
  file filePath: StaticString = #filePath,
  function: StaticString = #function,
  line: UInt = #line,
  column: UInt = #column
) async {
  let code = code()
  let imports = CompilationTesting.config.imports + imports
  let source =
    imports.isEmpty
    ? code
    : imports.map { "import \($0)" }.joined(separator: "\n") + "\n\n" + code
  let actual: String
  do {
    let diagnostics = try await compile(
      source,
      mode: mode,
      flags: flags
    )
    actual = diagnostics.isEmpty ? "" : render(diagnostics: diagnostics, in: source)
  } catch {
    actual = "Failed to compile: \(error)"
  }
  assertInlineSnapshot(
    of: actual,
    as: .lines,
    message: message(),
    record: (record ?? CompilationTesting.config.record).snapshotTestingRecord,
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

private struct CompilerDiagnostic {
  var line: Int
  var column: Int
  var severity: String
  var message: String
  var fixIts: [String] = []
}

private struct CompilerError: Error, CustomStringConvertible {
  var description: String
}

private func compile(
  _ source: String,
  mode: CompilationMode?,
  flags: [SwiftFlag]
) async throws -> [CompilerDiagnostic] {
  let mode = mode ?? CompilationTesting.config.mode
  var flags = (try moduleSearchFlags.get() + CompilationTesting.config.flags + flags)
    .flatMap(\.arguments)
  if let target = CompilationTesting.config.target {
    flags += try await target.flags()
  }
  let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("swift-compilation-testing")
    .appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(
    at: temporaryDirectory,
    withIntermediateDirectories: true
  )
  defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
  let sourceURL = temporaryDirectory.appendingPathComponent(mode.fileName)
  try source.write(to: sourceURL, atomically: true, encoding: .utf8)
  #if os(macOS)
    try? FileManager.default.createSymbolicLink(
      at: temporaryDirectory.appendingPathComponent("default.profraw"),
      withDestinationURL: URL(fileURLWithPath: "/dev/null")
    )
  #endif

  let arguments =
    flags + mode.flags + [
      "-emit-sil",
      "-o", temporaryDirectory.appendingPathComponent("main.sil").path,
      "-diagnostic-style", "llvm",
      sourceURL.path,
    ]

  let executable = CompilationTesting.config.toolchain.executable

  let result = try await Subprocess.run(
    executable,
    arguments: Arguments(arguments),
    workingDirectory: FilePath(temporaryDirectory.path),
    output: .discarded,
    error: .string(limit: .max)
  )
  let output = result.standardError

  var diagnostics: [CompilerDiagnostic] = []
  let sourceLines = source.components(separatedBy: "\n")
  let sourcePath = sourceURL.resolvingSymlinksInPath().path
  var expansionDiagnostics: [CompilerDiagnostic] = []
  var isReadingFixIt = false
  var isDiagnosticRecorded = false
  for outputLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
    let components = outputLine.split(
      separator: ":",
      maxSplits: 4,
      omittingEmptySubsequences: false
    )
    guard
      components.count == 5,
      let line = Int(components[1]),
      let column = Int(components[2]),
      case let severity = components[3].trimmingCharacters(in: .whitespaces),
      ["error", "warning", "note", "remark"].contains(severity)
    else {
      let line = String(outputLine)
      let sourceLine = diagnostics.last.flatMap { diagnostic -> String? in
        let index = diagnostic.line - 1
        return sourceLines.indices.contains(index) ? sourceLines[index] : nil
      }
      if line.trimmingCharacters(in: .whitespaces).isEmpty {
        isReadingFixIt = false
      } else if line.contains("^") || line.contains("~") {
        isReadingFixIt = isDiagnosticRecorded
      } else if isReadingFixIt,
        line != sourceLine,
        !sourceLines.contains(line.trimmingCharacters(in: .whitespaces))
      {
        diagnostics[diagnostics.count - 1].fixIts.append(line.trimmingCharacters(in: .whitespaces))
        isReadingFixIt = false
      }
      continue
    }
    isReadingFixIt = false
    isDiagnosticRecorded = false
    let file = String(components[0])
    guard
      file.hasSuffix("Source.swift")
        || file.hasSuffix("main.swift")
        || file.contains("/swift-generated-sources/@__swiftmacro")
    else {
      continue
    }
    // TODO: Multiline messages are not currently supported.
    let message = components[4].trimmingCharacters(in: .whitespaces)
    let recordedCount = diagnostics.count
    let isInSource =
      URL(fileURLWithPath: String(components[0])).resolvingSymlinksInPath().path == sourcePath
    let diagnostic = CompilerDiagnostic(
      line: line,
      column: column,
      severity: severity,
      message: message
    )
    if severity == "note", message.contains("in expansion of macro") {
      if isInSource {
        for var expansionDiagnostic in expansionDiagnostics {
          expansionDiagnostic.line = line
          expansionDiagnostic.column = column
          diagnostics.append(expansionDiagnostic)
        }
        expansionDiagnostics.removeAll()
      }
    } else if isInSource {
      diagnostics.append(diagnostic)
    } else if severity == "note" {
      if !expansionDiagnostics.isEmpty {
        expansionDiagnostics.append(diagnostic)
      } else if let last = diagnostics.last {
        diagnostics.append(
          CompilerDiagnostic(
            line: last.line,
            column: last.column,
            severity: severity,
            message: message
          )
        )
      }
    } else {
      expansionDiagnostics.append(diagnostic)
    }
    isDiagnosticRecorded = diagnostics.count > recordedCount
  }
  for var expansionDiagnostic in expansionDiagnostics {
    expansionDiagnostic.line = 1
    expansionDiagnostic.column = 1
    diagnostics.append(expansionDiagnostic)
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
  for (index, sourceLine) in sourceLines.enumerated() {
    renderedLines.append(sourceLine)
    for group in groups where group.line == index + 1 {
      let indent = String(
        sourceLine.prefix(max(0, group.column - 1)).map { $0 == "\t" ? $0 : " " }
      )
      renderedLines.append("\(indent)˄")
      for diagnostic in group.diagnostics {
        renderedLines.append("\(indent)╰─ \(diagnostic.severity): \(diagnostic.message)")
        for fixIt in diagnostic.fixIts {
          renderedLines.append("\(indent)╰─ fix-it: \(fixIt)")
        }
      }
    }
  }
  return renderedLines.joined(separator: "\n")
}

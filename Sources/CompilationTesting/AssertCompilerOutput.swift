import Foundation
import InlineSnapshotTesting
import Testing

/// Asserts that compiling a piece of Swift source code produces an expected output: SIL, LLVM IR,
/// assembly, a binary's sections or symbols, or the instructions a function uses.
///
/// The output is rendered inline into the test file, as with the diagnostics of
/// ``assertCompilation(mode:imports:flags:message:record:of:diagnostics:fileID:file:function:line:column:)``:
///
/// ```swift
/// await assertCompilation(.sil(function: "add(_:_:)"), flags: [.optimize(.speed)]) {
///   """
///   public func add(_ a: Int, _ b: Int) -> Int { a &+ b }
///   """
/// } output: {
///   """
///   sil @add(_:_:) : $@convention(thin) (Int, Int) -> Int {
///   …
///   """
/// }
/// ```
///
/// Code generation depends on the compiler and on the platform, so the same snippet can be
/// compiled for several targets or with several toolchains at once. Each combination's output
/// is rendered under a heading naming it, and combinations with identical output share one:
///
/// ```swift
/// await assertCompilation(
///   .assembly(function: "check()"),
///   flags: [.optimize(.speed)],
///   targets: [.macOS("13.0"), .macOS("26.0")]
/// ) {
///   """
///   public func check() -> Int {
///     if #available(macOS 15, *) { return 1 }
///     return 0
///   }
///   """
/// } output: {
///   """
///   ── arm64-apple-macos13.0 ──
///     …
///     bl      _stdlib_isOSVersionAtLeast(_:_:_:)
///     …
///   ── arm64-apple-macos26.0 ──
///     mov     w0, #0x1 ; =1
///     ret
///   """
/// }
/// ```
///
/// - Parameters:
///   - output: What to read from the compiled code, _e.g._ ``CompilerOutput/sil(function:raw:)``,
///     ``CompilerOutput/assembly(function:in:)``, or ``CompilerOutput/instructions(in:in:)``.
///   - mode: The compilation mode to use, or `nil` to inherit the ambient mode.
///   - imports: Additional module names to import. Appended after any ambient imports.
///   - flags: Additional flags to pass to the Swift compiler. Appended after any ambient flags.
///   - targets: The targets to compile for, or `nil` for the ambient target.
///   - toolchains: The toolchains to compile with, or `nil` for the ambient toolchain.
///   - message: An optional description of the assertion, for inclusion in test results.
///   - record: The snapshot recording mode, or `nil` to inherit the ambient mode.
///   - packageBuild: The configuration to build the package's modules in, for snippets that
///     import them, or `nil` to use the modules the tests were built with. Use `.release` to see
///     how clients' code compiles against the package's public API as it ships, with
///     cross-module optimization.
///   - message: An optional description of the assertion, for inclusion in test results.
///   - record: The snapshot recording mode, or `nil` to inherit the ambient mode.
///   - code: The Swift source code to compile.
///   - expected: An optional closure that returns a previously recorded snapshot of the output.
///   - fileID: The file ID in which failure occurred.
///   - filePath: The file in which failure occurred.
///   - function: The function where the assertion occurs.
///   - line: The line number on which failure occurred.
///   - column: The column on which failure occurred.
public func assertCompilation<Value: CustomStringConvertible>(
  _ output: CompilerOutput<Value>,
  mode: CompilationMode? = nil,
  imports: [String] = [],
  flags: [SwiftFlag] = [],
  targets: [CompilationTarget]? = nil,
  toolchains: [Toolchain]? = nil,
  packageBuild: BuildConfiguration? = nil,
  message: @autoclosure () -> String = "",
  record: RecordMode? = nil,
  of code: () -> String,
  output expected: (() -> String)? = nil,
  fileID: StaticString = #fileID,
  file filePath: StaticString = #filePath,
  function: StaticString = #function,
  line: UInt = #line,
  column: UInt = #column
) async {
  guard output.isSupportedOnHost else { return }
  let config = CompilationTesting.config
  let source = sourceWithImports(code(), imports: config.imports + imports)
  let actual = await renderMatrix(
    targets: targets ?? [config.target],
    toolchains: toolchains ?? [config.toolchain]
  ) { target, toolchain in
    try await compile(
      source,
      to: output,
      mode: mode ?? config.mode,
      flags: config.flags + flags,
      target: target,
      toolchain: toolchain,
      packageBuild: packageBuild.map {
        PackageBuild(
          packageDirectory: try PackageBuild.packageDirectory(containing: filePath),
          toolchain: toolchain,
          target: target,
          configuration: $0
        )
      }
    )
    .description
  }
  assertSnapshot(
    actual,
    matches: expected,
    trailingClosureOffset: 1,
    message: message(),
    record: record,
    fileID: fileID,
    file: filePath,
    function: function,
    line: line,
    column: column
  )
}

/// Asserts that compiling a module or product of the package under test produces an expected
/// output: a public or internal function's SIL, IR, or assembly, the symbols a module exports,
/// or the functions and sizes of an executable.
///
/// The module is compiled with the command SwiftPM uses for it, in a release build by default,
/// so the output is what the package ships:
///
/// ```swift
/// await assertCompilation(
///   .assembly(function: "fold(_:into:)").onHost(.macOS(.arm64)),
///   of: .module("MyLibrary")
/// ) {
///   """
///   …
///   """
/// }
///
/// await assertCompilation(.functions(module: "MyLibrary", in: .executable), of: .product("my-tool")) {
///   """
///   fold(_:into:)
///   sum(_:)
///   """
/// }
/// ```
///
/// - Parameters:
///   - output: What to read from the compiled code.
///   - subject: The module or product to compile.
///   - targets: The targets to build for, or `nil` for the host.
///   - toolchains: The toolchains to build with, or `nil` for the ambient toolchain.
///   - message: An optional description of the assertion, for inclusion in test results.
///   - record: The snapshot recording mode, or `nil` to inherit the ambient mode.
///   - expected: An optional closure that returns a previously recorded snapshot of the output.
///   - fileID: The file ID in which failure occurred.
///   - filePath: The file in which failure occurred. The package is the nearest directory
///     above it with a `Package.swift`.
///   - function: The function where the assertion occurs.
///   - line: The line number on which failure occurred.
///   - column: The column on which failure occurred.
public func assertCompilation<Value: CustomStringConvertible>(
  _ output: CompilerOutput<Value>,
  of subject: PackageSubject,
  targets: [CompilationTarget]? = nil,
  toolchains: [Toolchain]? = nil,
  message: @autoclosure () -> String = "",
  record: RecordMode? = nil,
  output expected: (() -> String)? = nil,
  fileID: StaticString = #fileID,
  file filePath: StaticString = #filePath,
  function: StaticString = #function,
  line: UInt = #line,
  column: UInt = #column
) async {
  guard output.isSupportedOnHost else { return }
  let config = CompilationTesting.config
  let actual = await renderMatrix(
    targets: targets ?? [nil],
    toolchains: toolchains ?? [config.toolchain]
  ) { target, toolchain in
    try await compile(
      subject,
      to: output,
      in: PackageBuild(
        packageDirectory: try PackageBuild.packageDirectory(containing: filePath),
        toolchain: toolchain,
        target: target,
        configuration: subject.configuration
      )
    )
    .description
  }
  assertSnapshot(
    actual,
    matches: expected,
    trailingClosureOffset: 0,
    message: message(),
    record: record,
    fileID: fileID,
    file: filePath,
    function: function,
    line: line,
    column: column
  )
}

/// Compiles a piece of Swift source code and returns an output read from it, for assertions
/// that are better expressed as predicates than snapshots: an instruction a loop must use, a
/// size limit, a symbol that must not be emitted.
///
/// ```swift
/// @Test func `sum vectorizes`() async throws {
///   let counts = try await compilerOutput(
///     .instructions(in: "sum(_:)"),
///     flags: [.optimize(.speed)]
///   ) {
///     """
///     public func sum(_ xs: [Int]) -> Int { xs.reduce(0, &+) }
///     """
///   }
///   #expect(counts["add.2d"] > 0)
/// }
/// ```
///
/// If the output is limited to other hosts with ``CompilerOutput/onHost(_:)``, the test is
/// cancelled.
///
/// - Parameters:
///   - output: What to read from the compiled code.
///   - mode: The compilation mode to use, or `nil` to inherit the ambient mode.
///   - imports: Additional module names to import. Appended after any ambient imports.
///   - flags: Additional flags to pass to the Swift compiler. Appended after any ambient flags.
///   - target: The target to compile for, or `nil` for the ambient target.
///   - toolchain: The toolchain to compile with, or `nil` for the ambient toolchain.
///   - packageBuild: The configuration to build the package's modules in, for snippets that
///     import them, or `nil` to use the modules the tests were built with.
///   - filePath: The file the test is in, to find the package for `packageBuild`.
///   - code: The Swift source code to compile.
/// - Returns: The output's value.
/// - Throws: An error if the code fails to compile or the output can't be read.
public func compilerOutput<Value>(
  _ output: CompilerOutput<Value>,
  mode: CompilationMode? = nil,
  imports: [String] = [],
  flags: [SwiftFlag] = [],
  target: CompilationTarget? = nil,
  toolchain: Toolchain? = nil,
  packageBuild: BuildConfiguration? = nil,
  file filePath: StaticString = #filePath,
  of code: () -> String
) async throws -> Value {
  try cancelUnlessSupported(output)
  let config = CompilationTesting.config
  let target = target ?? config.target
  let toolchain = toolchain ?? config.toolchain
  return try await compile(
    sourceWithImports(code(), imports: config.imports + imports),
    to: output,
    mode: mode ?? config.mode,
    flags: config.flags + flags,
    target: target,
    toolchain: toolchain,
    packageBuild: try packageBuild.map {
      PackageBuild(
        packageDirectory: try PackageBuild.packageDirectory(containing: filePath),
        toolchain: toolchain,
        target: target,
        configuration: $0
      )
    }
  )
}

/// Compiles a module or product of the package under test and returns an output read from it.
///
/// ```swift
/// @Test(.host(.arm64))
/// func `sum vectorizes`() async throws {
///   let counts = try await compilerOutput(.instructions(in: "sum(_:)"), of: .module("MyLibrary"))
///   #expect(counts["add.2d"] > 0)
/// }
/// ```
///
/// If the output is limited to other hosts with ``CompilerOutput/onHost(_:)``, the test is
/// cancelled.
///
/// - Parameters:
///   - output: What to read from the compiled code.
///   - subject: The module or product to compile.
///   - target: The target to build for, or `nil` for the host.
///   - toolchain: The toolchain to build with, or `nil` for the ambient toolchain.
///   - filePath: The file the test is in. The package is the nearest directory above it with a
///     `Package.swift`.
/// - Returns: The output's value.
/// - Throws: An error if the package fails to build or the output can't be read.
public func compilerOutput<Value>(
  _ output: CompilerOutput<Value>,
  of subject: PackageSubject,
  target: CompilationTarget? = nil,
  toolchain: Toolchain? = nil,
  file filePath: StaticString = #filePath
) async throws -> Value {
  try cancelUnlessSupported(output)
  return try await compile(
    subject,
    to: output,
    in: PackageBuild(
      packageDirectory: try PackageBuild.packageDirectory(containing: filePath),
      toolchain: toolchain ?? CompilationTesting.config.toolchain,
      target: target,
      configuration: subject.configuration
    )
  )
}

func sourceWithImports(_ code: String, imports: [String]) -> String {
  imports.isEmpty
    ? code
    : imports.map { "import \($0)" }.joined(separator: "\n") + "\n\n" + code
}

private func cancelUnlessSupported<Value>(_ output: CompilerOutput<Value>) throws {
  guard output.isSupportedOnHost
  else {
    try Test.cancel(
      "This compiler output applies only on \(HostPlatform.describe(output.hosts))"
    )
  }
}

/// Renders an output for every combination of target and toolchain, concurrently. Combinations
/// with identical output share a heading, so only differences stand out.
private func renderMatrix(
  targets: [CompilationTarget?],
  toolchains: [Toolchain],
  render: @escaping @Sendable (CompilationTarget?, Toolchain) async throws -> String
) async -> String {
  var cells: [(label: String, text: String)] = []
  var jobs: [(CompilationTarget?, Toolchain)] = []
  for toolchain in toolchains {
    for target in targets {
      let label =
        switch (toolchains.count > 1, targets.count > 1) {
        case (true, true): "\(toolchain.name) · \(target?.triple ?? "default")"
        case (true, false): toolchain.name
        default: target?.triple ?? "default"
        }
      cells.append((label, ""))
      jobs.append((target, toolchain))
    }
  }
  await withTaskGroup(of: (Int, String).self) { group in
    for (index, job) in jobs.enumerated() {
      group.addTask {
        do {
          return (index, try await render(job.0, job.1))
        } catch {
          return (index, "Failed: \(error)")
        }
      }
    }
    for await (index, text) in group {
      cells[index].text = text
    }
  }
  guard cells.count > 1 else { return cells[0].text }
  var groups: [(labels: [String], text: String)] = []
  for cell in cells {
    if let index = groups.firstIndex(where: { $0.text == cell.text }) {
      groups[index].labels.append(cell.label)
    } else {
      groups.append(([cell.label], cell.text))
    }
  }
  return
    groups
    .map { "── \($0.labels.joined(separator: ", ")) ──\n\($0.text)" }
    .joined(separator: "\n")
}

private func assertSnapshot(
  _ actual: String,
  matches expected: (() -> String)?,
  trailingClosureOffset: Int,
  message: String,
  record: RecordMode?,
  fileID: StaticString,
  file filePath: StaticString,
  function: StaticString,
  line: UInt,
  column: UInt
) {
  assertInlineSnapshot(
    of: actual,
    as: .lines,
    message: message,
    record: (record ?? CompilationTesting.config.record).snapshotTestingRecord,
    syntaxDescriptor: InlineSnapshotSyntaxDescriptor(
      trailingClosureLabel: "output",
      trailingClosureOffset: trailingClosureOffset
    ),
    matches: expected,
    fileID: fileID,
    file: filePath,
    function: function,
    line: line,
    column: column
  )
}

/// Compiles a snippet: against the modules the tests were built with, or against the package
/// built in a configuration of its own.
private func compile<Value>(
  _ source: String,
  to output: CompilerOutput<Value>,
  mode: CompilationMode,
  flags: [SwiftFlag],
  target: CompilationTarget?,
  toolchain: Toolchain,
  packageBuild: PackageBuild?
) async throws -> Value {
  var arguments: [String]
  if let packageBuild {
    let packageModules = try await packageBuild.importableModules()
    arguments = try await packageBuild.clientArguments(
      importing: importedModules(in: source).filter(packageModules.contains)
    )
    arguments += flags.flatMap(\.arguments)
  } else {
    arguments = (try moduleSearchFlags.get() + flags).flatMap(\.arguments)
  }
  if !arguments.contains("-module-name") {
    // A fixed module name keeps mangled names stable across runs.
    arguments += ["-module-name", "Source"]
  }
  if let target {
    arguments += try await target.flags()
  }
  let directory = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("swift-compilation-testing")
    .appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let sourceURL = directory.appendingPathComponent(mode.fileName)
  try source.write(to: sourceURL, atomically: true, encoding: .utf8)
  #if os(macOS)
    try? FileManager.default.createSymbolicLink(
      at: directory.appendingPathComponent("default.profraw"),
      withDestinationURL: URL(fileURLWithPath: "/dev/null")
    )
  #endif
  let outputURL = directory.appendingPathComponent(output.artifact.fileName)

  arguments +=
    mode.flags + output.artifact.arguments + [
      "-o", outputURL.path,
      "-diagnostic-style", "llvm",
      sourceURL.path,
    ]
  let result = try await runProcess(
    toolchain.executable,
    arguments,
    workingDirectory: directory
  )
  guard result.isSuccess
  else {
    throw ToolError(
      description: """
        'swiftc' terminated with status \(result.status): …

        \(result.standardError)
        """
    )
  }
  return try await output.read(
    CompilerArtifact(
      kind: output.artifact,
      url: outputURL,
      toolchain: toolchain,
      target: target,
      compilerOutput: result.standardError
    )
  )
}

/// Compiles a module of the package with its own command, or builds one of its products.
private func compile<Value>(
  _ subject: PackageSubject,
  to output: CompilerOutput<Value>,
  in build: PackageBuild
) async throws -> Value {
  let kind = output.artifact
  let url: URL
  switch subject.kind {
  case .module(let module):
    guard kind != .executable
    else {
      throw ToolError(
        description: "A module has no executable: read one from a product with .product(_:)."
      )
    }
    url = try await build.artifact(kind, forModule: module)
  case .product(let product):
    guard kind == .object || kind == .executable
    else {
      throw ToolError(
        description: """
          A product is a linked binary, so only binary outputs apply. Read \(kind) from its \
          module with .module(_:).
          """
      )
    }
    url = try await build.product(product)
  }
  return try await output.read(
    CompilerArtifact(
      kind: kind,
      url: url,
      toolchain: build.toolchain,
      target: build.target,
      compilerOutput: ""
    )
  )
}

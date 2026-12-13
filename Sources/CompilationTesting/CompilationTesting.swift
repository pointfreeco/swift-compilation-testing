/// Customizes `assertCompilation` for the duration of an operation.
///
/// Use this operation to customize how the `assertCompilation` function behaves in a test. It is
/// most convenient to use in the context of XCTest where you can wrap `invokeTest` of an
/// `XCTestCase` subclass so that the configuration applies to every test method.
///
/// > Note: To customize tests when using Swift's native Testing library, use the
/// > ``Testing/Trait/compilation(mode:imports:flags:target:toolchain:record:)`` trait.
///
/// For example, to compile every assertion in a test class as a `main.swift` file with a
/// particular language mode:
///
/// ```swift
/// class FeatureTests: XCTestCase {
///   override func invokeTest() {
///     withCompilationTesting(
///       mode: .main,
///       imports: ["MyLibrary"],
///       flags: [.languageMode(.v6)]
///     ) {
///       super.invokeTest()
///     }
///   }
/// }
/// ```
///
/// - Parameters:
///   - mode: The compilation mode to use, or `nil` to inherit the mode already in scope.
///   - imports: Module names to import, appended after any imports already in scope.
///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
///   - target: The target to compile for, or `nil` to inherit the target already in scope.
///   - toolchain: The toolchain to compile with, or `nil` to inherit the toolchain already in
///     scope.
///   - record: The snapshot recording mode, or `nil` to inherit the current mode.
///   - operation: The operation to perform.
public func withCompilationTesting<R>(
  mode: CompilationMode? = nil,
  imports: [String] = [],
  flags: [SwiftFlag] = [],
  target: CompilationTarget? = nil,
  toolchain: Toolchain? = nil,
  record: RecordMode? = nil,
  operation: () throws -> R
) rethrows -> R {
  let config = CompilationTesting.Config(
    mode: mode ?? CompilationTesting.config.mode,
    imports: CompilationTesting.config.imports + imports,
    flags: CompilationTesting.config.flags + flags,
    target: target ?? CompilationTesting.config.target,
    toolchain: toolchain ?? CompilationTesting.config.toolchain,
    record: record ?? CompilationTesting.config.record
  )
  return try CompilationTesting.$config.withValue(config) {
    try operation()
  }
}

/// Customizes `assertCompilation` for the duration of an asynchronous operation.
///
/// See `withCompilationTesting(mode:imports:flags:target:toolchain:record:operation:)` for more information.
public func withCompilationTesting<R>(
  mode: CompilationMode? = nil,
  imports: [String] = [],
  flags: [SwiftFlag] = [],
  target: CompilationTarget? = nil,
  toolchain: Toolchain? = nil,
  record: RecordMode? = nil,
  operation: () async throws -> R
) async rethrows -> R {
  let config = CompilationTesting.Config(
    mode: mode ?? CompilationTesting.config.mode,
    imports: CompilationTesting.config.imports + imports,
    flags: CompilationTesting.config.flags + flags,
    target: target ?? CompilationTesting.config.target,
    toolchain: toolchain ?? CompilationTesting.config.toolchain,
    record: record ?? CompilationTesting.config.record
  )
  return try await CompilationTesting.$config.withValue(config) {
    try await operation()
  }
}

enum CompilationTesting {
  struct Config {
    var mode: CompilationMode = .library
    var imports: [String] = []
    var flags: [SwiftFlag] = []
    var target: CompilationTarget? = nil
    var toolchain: Toolchain = .default
    var record: RecordMode = .missing
  }

  @TaskLocal static var config = Config()
}

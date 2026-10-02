/// Customizes `assertCompilation` for the duration of an operation.
///
/// Use this operation to customize how the `assertCompilation` function behaves in a test. It is
/// most convenient to use in the context of XCTest where you can wrap `invokeTest` of an
/// `XCTestCase` subclass so that the configuration applies to every test method.
///
/// > Note: To customize tests when using Swift's native Testing library, use the
/// > ``Testing/Trait/compilation(mode:flags:)`` trait.
///
/// For example, to compile every assertion in a test class as a `main.swift` file with a
/// particular language mode:
///
/// ```swift
/// class FeatureTests: XCTestCase {
///   override func invokeTest() {
///     withCompilationTesting(mode: .main, flags: [.languageMode(.v6)]) {
///       super.invokeTest()
///     }
///   }
/// }
/// ```
///
/// Compilation mode inherits from an outer scope when omitted, and otherwise overrides it. The
/// root default is ``CompilationMode/library``. Flags passed here are appended after any already
/// in scope, and flags passed to `assertCompilation` itself are appended after that. Because the
/// compiler treats the last occurrence of most options as authoritative, more specific flags
/// win.
///
/// - Parameters:
///   - mode: The compilation mode to use, or `nil` to inherit the mode already in scope.
///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
///   - operation: The operation to perform.
public func withCompilationTesting<R>(
  mode: CompilationMode? = nil,
  flags: [SwiftFlag] = [],
  operation: () throws -> R
) rethrows -> R {
  let config = CompilationTesting.Config(
    mode: mode ?? CompilationTesting.config.mode,
    flags: CompilationTesting.config.flags + flags
  )
  return try CompilationTesting.$config.withValue(config) {
    try operation()
  }
}

/// Customizes `assertCompilation` for the duration of an asynchronous operation.
///
/// See `withCompilationTesting(mode:flags:operation:)` for more information.
public func withCompilationTesting<R>(
  mode: CompilationMode? = nil,
  flags: [SwiftFlag] = [],
  operation: () async throws -> R
) async rethrows -> R {
  let config = CompilationTesting.Config(
    mode: mode ?? CompilationTesting.config.mode,
    flags: CompilationTesting.config.flags + flags
  )
  return try await CompilationTesting.$config.withValue(config) {
    try await operation()
  }
}

enum CompilationTesting {
  struct Config {
    var mode: CompilationMode = .library
    var flags: [SwiftFlag] = []
  }

  @TaskLocal static var config = Config()
}

#if os(macOS) || os(Linux) || os(Windows)
  enum CompilationTesting {
    @TaskLocal static var flags: [SwiftFlag] = []
  }

  /// Customizes `assertCompilation` for the duration of an operation.
  ///
  /// Use this operation to customize how the `assertCompilation` function behaves in a test. It is
  /// most convenient to use in the context of XCTest where you can wrap `invokeTest` of an
  /// `XCTestCase` subclass so that the configuration applies to every test method.
  ///
  /// > Note: To customize tests when using Swift's native Testing library, use the
  /// > ``Testing/Trait/compilation(flags:)`` trait.
  ///
  /// For example, to compile every assertion in a test class with a particular language mode:
  ///
  /// ```swift
  /// class FeatureTests: XCTestCase {
  ///   override func invokeTest() {
  ///     withCompilationTesting(flags: [.languageMode(.v6)]) {
  ///       super.invokeTest()
  ///     }
  ///   }
  /// }
  /// ```
  ///
  /// Flags passed here are appended after any already in scope, and flags passed to
  /// `assertCompilation` itself are appended after that. Because the compiler treats the last
  /// occurrence of most options as authoritative, more specific flags win.
  ///
  /// - Parameters:
  ///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
  ///   - operation: The operation to perform.
  public func withCompilationTesting<R>(
    flags: [SwiftFlag] = [],
    operation: () throws -> R
  ) rethrows -> R {
    try CompilationTesting.$flags.withValue(CompilationTesting.flags + flags) {
      try operation()
    }
  }

  /// Customizes `assertCompilation` for the duration of an asynchronous operation.
  ///
  /// See `withCompilationTesting(flags:operation:)` for more information.
  public func withCompilationTesting<R>(
    flags: [SwiftFlag] = [],
    operation: () async throws -> R
  ) async rethrows -> R {
    try await CompilationTesting.$flags.withValue(CompilationTesting.flags + flags) {
      try await operation()
    }
  }
#endif

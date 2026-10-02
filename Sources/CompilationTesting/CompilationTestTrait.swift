#if canImport(Testing) && (os(macOS) || os(Linux) || os(Windows))
  import Testing

  /// A trait that configures compilation testing.
  public struct _CompilationTestTrait: SuiteTrait, TestTrait {
    public let isRecursive = true
    let flags: [SwiftFlag]
  }

  extension Trait where Self == _CompilationTestTrait {
    /// Configure compilation testing in a suite or test.
    ///
    /// For example, to compile every assertion in a suite with a particular language mode:
    ///
    /// ```swift
    /// @Suite(.compilation(flags: [.languageMode(.v6)]))
    /// struct FeatureTests {
    ///   // ...
    /// }
    /// ```
    ///
    /// Flags accumulate: flags passed here are appended after any already in scope, and flags
    /// passed to `assertCompilation` itself are appended after that. Because the compiler treats
    /// the last occurrence of most options as authoritative, more specific flags win.
    ///
    /// - Parameters:
    ///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
    public static func compilation(
      flags: [SwiftFlag] = []
    ) -> Self {
      _CompilationTestTrait(flags: flags)
    }
  }

  extension _CompilationTestTrait: TestScoping {
    public func provideScope(
      for test: Test,
      testCase: Test.Case?,
      performing function: () async throws -> Void
    ) async throws {
      try await withCompilationTesting(flags: flags) {
        try await function()
      }
    }
  }
#endif

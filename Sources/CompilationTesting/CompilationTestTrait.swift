import Testing

/// A trait that configures compilation testing.
public struct _CompilationTestTrait: SuiteTrait, TestTrait {
  public let isRecursive = true
  let flags: [SwiftFlag]
  let imports: [String]
  let mode: CompilationMode?
  let record: RecordMode?
}

extension Trait where Self == _CompilationTestTrait {
  /// Configure compilation testing in a suite or test.
  ///
  /// For example, to compile every assertion in a suite with a particular language mode:
  ///
  /// ```swift
  /// @Suite(
  ///   .compilation(
  ///     mode: .main,
  ///     imports: ["MyLibrary"],
  ///     flags: [.languageMode(.v6)]
  ///   )
  /// )
  /// struct FeatureTests {
  ///   // ...
  /// }
  /// ```
  ///
  /// Compilation mode inherits from an outer scope when omitted, and otherwise overrides it. The
  /// root default is ``CompilationMode/library``. Imports and flags accumulate, with values passed
  /// directly to `assertCompilation` added last. Because the compiler treats the last occurrence
  /// of most options as authoritative, more specific flags win.
  ///
  /// - Parameters:
  ///   - mode: The compilation mode to use, or `nil` to inherit the mode already in scope.
  ///   - imports: Module names to import, appended after any imports already in scope.
  ///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
  ///   - record: The snapshot recording mode, or `nil` to inherit the mode already in scope.
  public static func compilation(
    mode: CompilationMode? = nil,
    imports: [String] = [],
    flags: [SwiftFlag] = [],
    record: RecordMode? = nil
  ) -> Self {
    _CompilationTestTrait(flags: flags, imports: imports, mode: mode, record: record)
  }
}

extension _CompilationTestTrait: TestScoping {
  public func provideScope(
    for test: Test,
    testCase: Test.Case?,
    performing function: () async throws -> Void
  ) async throws {
    try await withCompilationTesting(mode: mode, imports: imports, flags: flags, record: record) {
      try await function()
    }
  }
}

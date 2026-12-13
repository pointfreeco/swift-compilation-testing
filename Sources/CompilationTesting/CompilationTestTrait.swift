import Testing

extension Trait where Self == _CompilationTestTrait {
  /// Configure compilation testing in a suite or test.
  ///
  /// This allows you to override the compilation mode (library or top-level executable), default
  /// imports, and Swift flags to use for each assertion in a test or suite:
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
  /// - Parameters:
  ///   - mode: The compilation mode to use, or `nil` to inherit the mode already in scope.
  ///   - imports: Module names to import, appended after any imports already in scope.
  ///   - flags: Flags to pass to the Swift compiler, appended after any flags already in scope.
  ///   - target: The target to compile for, or `nil` to inherit the target already in scope.
  ///   - toolchain: The toolchain to compile with, or `nil` to inherit the toolchain already in
  ///     scope.
  ///   - record: The snapshot recording mode, or `nil` to inherit the mode already in scope.
  public static func compilation(
    mode: CompilationMode? = nil,
    imports: [String] = [],
    flags: [SwiftFlag] = [],
    target: CompilationTarget? = nil,
    toolchain: Toolchain? = nil,
    record: RecordMode? = nil
  ) -> Self {
    _CompilationTestTrait(
      flags: flags,
      imports: imports,
      mode: mode,
      record: record,
      target: target,
      toolchain: toolchain
    )
  }
}

extension Trait where Self == ConditionTrait {
  /// Enables a test only when a toolchain's compiler version falls in a range.
  ///
  /// Use it for expectations that only hold for some compilers, such as a code generation
  /// improvement in a newer release:
  ///
  /// ```swift
  /// @Test(.swiftCompiler(atLeast: "6.5"))
  /// func `scalar comparisons are one instruction`() async throws {
  ///   // …
  /// }
  /// ```
  ///
  /// - Parameters:
  ///   - minimum: The oldest compiler version the test supports, or `nil` for no lower bound.
  ///   - maximum: The compiler version the test stops supporting, or `nil` for no upper bound.
  ///   - toolchain: The toolchain whose compiler to check, or `nil` for the default toolchain.
  public static func swiftCompiler(
    atLeast minimum: CompilerVersion? = nil,
    below maximum: CompilerVersion? = nil,
    toolchain: Toolchain? = nil
  ) -> Self {
    let bounds = [minimum.map { "≥ \($0)" }, maximum.map { "< \($0)" }].compactMap { $0 }
    return .enabled("Requires a Swift compiler \(bounds.joined(separator: " and "))") {
      try await (toolchain ?? .default).version().isIn(atLeast: minimum, below: maximum)
    }
  }
}

public struct _CompilationTestTrait: SuiteTrait, TestTrait {
  public let isRecursive = true
  let flags: [SwiftFlag]
  let imports: [String]
  let mode: CompilationMode?
  let record: RecordMode?
  let target: CompilationTarget?
  let toolchain: Toolchain?
}

extension _CompilationTestTrait: TestScoping {
  public func provideScope(
    for test: Test,
    testCase: Test.Case?,
    performing function: () async throws -> Void
  ) async throws {
    try await withCompilationTesting(
      mode: mode,
      imports: imports,
      flags: flags,
      target: target,
      toolchain: toolchain,
      record: record
    ) {
      try await function()
    }
  }
}

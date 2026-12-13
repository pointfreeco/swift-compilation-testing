import Foundation

/// A flag to pass to the Swift compiler.
///
/// A flag represents zero or more command line arguments, and comes with static constructors
/// for common, testing-relevant compiler options, mirroring the vocabulary of SwiftPM's
/// `SwiftSetting`:
///
/// ```swift
/// await assertCompilation(
///   flags: [.languageMode(.v6), .defaultIsolation(MainActor.self)]
/// ) {
///   """
///   // ...
///   """
/// }
/// ```
///
/// A flag can also be expressed as a string literal, where each literal is a single command
/// line argument, so untyped flags can be passed alongside typed ones:
///
/// ```swift
/// await assertCompilation(
///   flags: [.languageMode(.v6), "-verify-additional-prefix", "expected-"]
/// ) {
///   """
///   // ...
///   """
/// }
/// ```
///
/// And because this is an ordinary struct, flags the library does not ship with, or bundles of
/// flags a project uses repeatedly, can be defined in an extension:
///
/// ```swift
/// extension SwiftFlag {
///   static let strictestConcurrency = Self(arguments: [
///     "-swift-version", "6",
///     "-strict-concurrency=complete",
///     "-enable-upcoming-feature", "ExistentialAny",
///   ])
/// }
/// ```
public struct SwiftFlag: Sendable, ExpressibleByStringLiteral {
  /// The command line arguments this flag expands to.
  public var arguments: [String]

  /// Initializes a flag from command line arguments.
  ///
  /// - Parameter arguments: The command line arguments this flag expands to.
  public init(arguments: [String]) {
    self.arguments = arguments
  }

  /// Initializes a flag from a string literal representing a single command line argument.
  public init(stringLiteral value: String) {
    self.init(arguments: [value])
  }

  /// Compiles in a specific language mode, _e.g._ `-swift-version 6`.
  public static func languageMode(_ mode: LanguageMode) -> Self {
    Self(arguments: ["-swift-version", mode.rawValue])
  }

  /// Compiles with a default actor isolation, _e.g._ `-default-isolation MainActor`.
  public static func defaultIsolation(_ isolation: MainActor.Type?) -> Self {
    Self(arguments: ["-default-isolation", isolation.map { _ in "MainActor" } ?? "nonisolated"])
  }

  /// Enables an upcoming feature, _e.g._ `-enable-upcoming-feature ExistentialAny`.
  public static func enableUpcomingFeature(_ name: String) -> Self {
    Self(arguments: ["-enable-upcoming-feature", name])
  }

  /// Enables an experimental feature, _e.g._ `-enable-experimental-feature Embedded`.
  public static func enableExperimentalFeature(_ name: String) -> Self {
    Self(arguments: ["-enable-experimental-feature", name])
  }

  /// Compiles with a strict concurrency checking level, _e.g._
  /// `-strict-concurrency=complete`.
  public static func strictConcurrency(_ level: StrictConcurrency) -> Self {
    Self(arguments: ["-strict-concurrency=\(level.rawValue)"])
  }

  /// Defines a compilation condition, _e.g._ `-D DEBUG`.
  public static func define(_ name: String) -> Self {
    Self(arguments: ["-D", name])
  }

  /// Adds a directory to the module import search path, _i.e._ `-I <path>`.
  public static func importPath(_ url: URL) -> Self {
    Self(arguments: ["-I", url.path])
  }

  /// Adds a directory to the framework search path, _i.e._ `-F <path>`.
  public static func frameworkPath(_ url: URL) -> Self {
    Self(arguments: ["-F", url.path])
  }

  /// Loads a Clang module map, _i.e._ `-Xcc -fmodule-map-file=<path>`.
  public static func moduleMap(_ url: URL) -> Self {
    Self(arguments: ["-Xcc", "-fmodule-map-file=\(url.path)"])
  }

  /// Adds a directory to the Clang header search path, _i.e._ `-Xcc -I <path>`.
  public static func headerSearchPath(_ url: URL) -> Self {
    Self(arguments: ["-Xcc", "-I", "-Xcc", url.path])
  }

  /// Loads a macro implementation from a compiler plugin executable, _i.e._
  /// `-load-plugin-executable <path>#<module>`.
  ///
  /// Plugin executables in the current test's build directory are automatically loaded, so
  /// that code compiled by `assertCompilation` can use macros from the package under test and
  /// its dependencies.
  ///
  /// - Parameters:
  ///   - url: The path to a macro plugin executable, as built by SwiftPM for a `.macro`
  ///     target.
  ///   - module: The name of the macro implementation module the executable provides.
  public static func loadPluginExecutable(_ url: URL, module: String) -> Self {
    Self(arguments: ["-load-plugin-executable", "\(url.path)#\(module)"])
  }

  /// Compiles with an optimization level, _e.g._ `-O`.
  ///
  /// Matters most for outputs other than diagnostics, such as SIL, assembly, and binary sizes.
  public static func optimize(_ level: OptimizationLevel) -> Self {
    Self(arguments: [level.rawValue])
  }

  /// Escalates all warnings to errors, _i.e._ `-warnings-as-errors`.
  public static let warningsAsErrors = Self(arguments: ["-warnings-as-errors"])

  public static let noWarningsAsErrors = Self(arguments: ["-no-warnings-as-errors"])

  /// Enables strict memory safety checking, _i.e._ `-strict-memory-safety`.
  public static let strictMemorySafety = Self(arguments: ["-strict-memory-safety"])

  /// A flag of arbitrary command line arguments.
  ///
  /// - Parameter arguments: The command line arguments this flag expands to.
  public static func custom(_ arguments: String...) -> Self {
    Self(arguments: arguments)
  }

  /// A Swift language mode, as passed to `-swift-version`.
  public struct LanguageMode {
    public var rawValue: String
    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }
    public static var v4: Self { Self("4") }
    public static var v4_2: Self { Self("4.2") }
    public static var v5: Self { Self("5") }
    public static var v6: Self { Self("6") }
  }

  /// An optimization level: `-Onone`, `-O`, `-Osize`, or `-Ounchecked`.
  public struct OptimizationLevel: Sendable {
    public var rawValue: String
    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }
    public static var none: Self { Self("-Onone") }
    public static var speed: Self { Self("-O") }
    public static var size: Self { Self("-Osize") }
    public static var unchecked: Self { Self("-Ounchecked") }
  }

  /// A strict concurrency checking level, as passed to `-strict-concurrency`.
  public struct StrictConcurrency {
    public var rawValue: String
    public init(_ rawValue: String) {
      self.rawValue = rawValue
    }
    public static var minimal: Self { Self("minimal") }
    public static var targeted: Self { Self("targeted") }
    public static var complete: Self { Self("complete") }
  }
}

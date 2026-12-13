import Foundation

/// Code from the package under test to compile, in place of a snippet: one of its modules, or
/// one of its executable products.
///
/// A module is compiled with exactly the command SwiftPM uses for it: its sources, settings, and
/// dependencies, in a build configuration of its own (release by default). The package is built
/// in a scratch directory of its own, `.build/compilation-testing`, so the test build is left
/// alone; later runs only rebuild what changed.
///
/// ```swift
/// // An internal function's machine code, as the optimizer left it.
/// await assertCompilation(.assembly(function: "fold(_:into:)"), of: .module("MyLibrary"))
///
/// // The size of a library's code in a release executable.
/// let size = try await compilerOutput(
///   .size(ofModule: "MyLibrary", in: .executable),
///   of: .product("my-tool")
/// )
/// ```
///
/// > Important: Modules and products are built for the host, or for a target given with
/// > `targets:`, so their machine code depends on it. Limit such assertions to the hosts they were
/// > recorded on with ``CompilerOutput/onHost(_:)`` or the ``Testing/Trait/host(_:)`` trait.
public struct PackageSubject: Sendable, CustomStringConvertible {
  enum Kind: Sendable, Hashable {
    case module(String)
    case product(String)
  }
  let kind: Kind

  /// The configuration the package is built in.
  public var configuration: BuildConfiguration

  /// A module (a SwiftPM target) of the package. All outputs but executables apply: SIL, IR,
  /// assembly, and the module's object file.
  public static func module(
    _ name: String,
    configuration: BuildConfiguration = .release
  ) -> Self {
    Self(kind: .module(name), configuration: configuration)
  }

  /// An executable product of the package. Binary outputs apply, read from the linked
  /// executable, whether they ask for `.object` or `.executable`.
  public static func product(
    _ name: String,
    configuration: BuildConfiguration = .release
  ) -> Self {
    Self(kind: .product(name), configuration: configuration)
  }

  public var description: String {
    switch kind {
    case .module(let name): "module \(name)"
    case .product(let name): "product \(name)"
    }
  }
}

/// A SwiftPM build configuration.
public enum BuildConfiguration: String, Sendable {
  case debug
  case release
}
